"""핑 중계가 PING에만 대신 답하고 나머지 프레임은 바꾸지 않는지 확인한다."""

import asyncio
import subprocess
import sys
import unittest
from pathlib import Path

from firestore_ping_relay import PREFACE, Relay, read_frame


def frame(kind, flags=0, body=b"", stream=0):
    return len(body).to_bytes(3, "big") + bytes([kind, flags]) + stream.to_bytes(4, "big") + body


PING = frame(0x6, body=b"12345678")
PING_ANSWER = frame(0x6, 0x1, b"12345678")
DATA = frame(0x0, body=b"x" * 16384, stream=1)


class RelayTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        accepted = asyncio.get_running_loop().create_future()
        emulator = await asyncio.start_server(lambda r, w: accepted.set_result((r, w)), "127.0.0.1", 0)
        relay = await asyncio.start_server(
            Relay(emulator.sockets[0].getsockname()[1]).handle, "127.0.0.1", 0)
        self.addCleanup(emulator.close)
        self.addCleanup(relay.close)
        self.app_in, self.app_out = await asyncio.open_connection(*relay.sockets[0].getsockname())
        self.addCleanup(self.app_out.close)
        self.app_out.write(PREFACE)
        self.server_in, self.server_out = await asyncio.wait_for(accepted, 5)
        self.addCleanup(self.server_out.close)
        self.assertEqual(await self.server_in.readexactly(len(PREFACE)), PREFACE)

    async def next_frame(self, reader):
        return b"".join(await asyncio.wait_for(read_frame(reader), 5))

    async def test_ping_is_answered_without_reaching_the_emulator(self):
        """앱의 PING은 중계가 답하고, 에뮬레이터에는 그 뒤의 프레임만 간다."""
        self.app_out.write(PING + DATA)
        self.assertEqual(await self.next_frame(self.app_in), PING_ANSWER)
        self.assertEqual(await self.next_frame(self.server_in), DATA)

    async def test_other_frames_pass_unchanged(self):
        """에뮬레이터가 보낸 PING과 앱의 답, 데이터는 그대로 오간다."""
        self.server_out.write(PING + DATA)
        self.assertEqual(await self.next_frame(self.app_in), PING)
        self.assertEqual(await self.next_frame(self.app_in), DATA)
        self.app_out.write(PING_ANSWER)
        self.assertEqual(await self.next_frame(self.server_in), PING_ANSWER)

    async def test_answer_waits_until_header_block_ends(self):
        """헤더 묶음이 끝나기 전에는 PING 답을 끼워 넣지 않는다."""
        headers, rest = frame(0x1, body=b"a", stream=1), frame(0x9, 0x4, b"b", 1)
        self.server_out.write(headers)
        self.assertEqual(await self.next_frame(self.app_in), headers)
        self.app_out.write(PING + DATA)
        # DATA가 에뮬레이터에 닿았으면 앞의 PING은 이미 처리됐다.
        self.assertEqual(await self.next_frame(self.server_in), DATA)
        self.server_out.write(rest)
        self.assertEqual(await self.next_frame(self.app_in), rest)
        self.assertEqual(await self.next_frame(self.app_in), PING_ANSWER)

    async def test_closed_emulator_closes_the_app_connection(self):
        """에뮬레이터가 연결을 닫으면 앱 쪽도 닫아 SDK가 바로 다시 연결하게 한다."""
        self.server_out.close()
        self.assertEqual(await asyncio.wait_for(self.app_in.read(), 5), b"")


class RelayCommandTest(unittest.TestCase):
    def test_command_status_and_arguments_are_kept(self):
        """감싼 명령의 인자와 종료 코드를 그대로 전한다."""
        result = subprocess.run(
            [sys.executable, str(Path(__file__).with_name("firestore_ping_relay.py")), "0", "1",
             "sh", "-c", 'printf "%s\\n" "$1"; exit 7', "sh", "Smoke card (1/6)"],
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(result.returncode, 7, result.stderr)
        self.assertIn("Smoke card (1/6)\n", result.stdout)
        self.assertIn("MAESTRO_RELAY connections=0 pings=0", result.stdout)


if __name__ == "__main__":
    unittest.main()
