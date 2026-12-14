"""iOS smoke 결과에서 한 번 더 돌릴 Flow 파일을 고른다.

Firestore 에뮬레이터가 iOS CI에서 다시 연결된 요청을 가끔 깨뜨려(netty 버퍼 오류 뒤 보안 규칙 평가 오류),
앱은 맞게 동작해도 Flow 하나가 실패한다. 그런 실패만 한 번 더 확인하고, 그 밖의 실패는 그대로 드러낸다.
다시 돌릴 Flow가 있으면 파일 경로를 한 줄씩 출력하고 0으로, 아니면 이유를 stderr에 남기고 1로 끝난다.
"""

import sys
import xml.etree.ElementTree as ElementTree
from pathlib import Path


# 둘 이상 실패하면 에뮬레이터보다 앱이나 기기 문제일 가능성이 커서 다시 돌리지 않는다.
MAX_RERUN = 1


def failed_names(results):
    """JUnit 결과에서 실패한 Flow 이름을 순서대로 돌려준다."""
    root = ElementTree.parse(results).getroot()
    names = []
    for case in root.iter("testcase"):
        failed = case.find("failure") is not None or case.find("error") is not None
        if failed or case.get("status", "SUCCESS") != "SUCCESS":
            names.append(case.get("name", ""))
    return names


def flow_files(flows):
    """Flow 파일의 머리말 `name:`으로 이름 → 파일 표를 만든다."""
    files = {}
    for path in sorted(Path(flows).glob("*.yaml")):
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.strip() == "---":
                break
            if line.startswith("name:"):
                files[line[len("name:"):].strip()] = path
    return files


def rerun_targets(results, flows):
    """다시 돌릴 Flow 파일 목록과, 다시 돌리지 않을 때의 이유를 돌려준다."""
    try:
        names = failed_names(results)
    except (OSError, ElementTree.ParseError) as error:
        return [], f"결과 파일을 읽지 못했습니다: {error}"
    if not names:
        return [], "결과에 실패한 Flow가 없습니다(드라이버나 에뮬레이터가 먼저 멈췄을 수 있습니다)."
    if len(names) > MAX_RERUN:
        return [], f"실패한 Flow가 {len(names)}개라 다시 돌리지 않습니다."
    files = flow_files(flows)
    missing = [name for name in names if name not in files]
    if missing:
        return [], f"Flow 파일을 찾지 못했습니다: {', '.join(missing)}"
    return [files[name] for name in names], None


def main(argv):
    if len(argv) != 3:
        print("사용법: maestro_failed_flows.py <results.xml> <Flow 폴더>", file=sys.stderr)
        return 2
    targets, reason = rerun_targets(argv[1], argv[2])
    if reason:
        print(reason, file=sys.stderr)
        return 1
    for path in targets:
        print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
