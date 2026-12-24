"""iOS 앱과 Firestore 에뮬레이터 사이에서 HTTP/2 PING에만 대신 답하고, 나머지는 그대로 전달한다.

iOS SDK는 30초마다 PING을 보내는데 에뮬레이터는 5분보다 잦은 PING을 too_many_pings로 끊는다.
끊긴 뒤 저장하면 목록 구독이 되살아나지 않을 수 있다(docs/maestro.md의 '핑 중계').

사용법: python3 firestore_ping_relay.py <받는 포트> <에뮬레이터 포트> <명령> [인자...]
중계를 켠 채 명령을 실행하고, 그 명령의 종료 코드로 끝난다.
"""

import asyncio
import signal
import sys

PREFACE = b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
HEADERS, PUSH_PROMISE, PING, GOAWAY, CONTINUATION = 0x1, 0x5, 0x6, 0x7, 0x9
ACK = 0x1
END_HEADERS = 0x4


async def read_frame(reader):
    header = await reader.readexactly(9)
    return header, await reader.readexactly(int.from_bytes(header[:3], "big"))


class Relay:
    def __init__(self, target_port):
        self.target_port = target_port
        self.connections = 0
        self.pings = 0

    async def handle(self, client_reader, client_writer):
        self.connections += 1
        server_writer = None
        tasks = []
        try:
            # Firestore SDK는 처음부터 HTTP/2로 연결한다. 다른 연결은 받지 않는다.
            if await client_reader.readexactly(len(PREFACE)) != PREFACE:
                return
            server_reader, server_writer = await asyncio.open_connection("127.0.0.1", self.target_port)
            server_writer.write(PREFACE)
            # 헤더 묶음 사이에는 다른 프레임을 끼울 수 없어서, 그동안의 PING 답은 모아 둔다.
            state = {"in_headers": False, "answers": []}
            tasks = [
                asyncio.create_task(self._to_server(client_reader, server_writer, client_writer, state)),
                asyncio.create_task(self._to_client(server_reader, client_writer, state)),
            ]
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
        except (asyncio.IncompleteReadError, ConnectionError):
            pass  # 한쪽이 연결을 닫았다. 아래에서 다른 쪽도 닫는다.
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            client_writer.close()
            if server_writer is not None:
                server_writer.close()

    async def _to_server(self, reader, server, client, state):
        while True:
            header, body = await read_frame(reader)
            if header[3] == PING and not header[4] & ACK:
                self.pings += 1
                answer = header[:4] + bytes([ACK]) + header[5:] + body
                if state["in_headers"]:
                    state["answers"].append(answer)
                else:
                    client.write(answer)
                    await client.drain()
                continue
            server.write(header + body)
            await server.drain()

    async def _to_client(self, reader, client, state):
        while True:
            header, body = await read_frame(reader)
            if header[3] == GOAWAY:
                print(f"MAESTRO_RELAY goaway code={int.from_bytes(body[4:8], 'big')}", flush=True)
            client.write(header + body)
            if header[3] in (HEADERS, PUSH_PROMISE, CONTINUATION):
                state["in_headers"] = not header[4] & END_HEADERS
            if not state["in_headers"]:
                for answer in state["answers"]:
                    client.write(answer)
                state["answers"].clear()
            await client.drain()


async def run(listen_port, target_port, command):
    relay = Relay(target_port)
    server = await asyncio.start_server(relay.handle, "127.0.0.1", listen_port)
    process = await asyncio.create_subprocess_exec(*command)

    def stop():
        if process.returncode is None:
            process.terminate()

    loop = asyncio.get_running_loop()
    loop.add_signal_handler(signal.SIGTERM, stop)
    # Ctrl+C는 명령에도 같이 가므로 그 명령이 끝나기를 기다린다.
    loop.add_signal_handler(signal.SIGINT, lambda: None)
    status = await process.wait()
    server.close()
    print(f"MAESTRO_RELAY connections={relay.connections} pings={relay.pings}", flush=True)
    # 신호로 끝난 명령은 셸과 같은 종료 코드(128 + 신호)로 바꾼다.
    return status if status >= 0 else 128 - status


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit("사용법: firestore_ping_relay.py <받는 포트> <에뮬레이터 포트> <명령> [인자...]")
    sys.exit(asyncio.run(run(int(sys.argv[1]), int(sys.argv[2]), sys.argv[3:])))
