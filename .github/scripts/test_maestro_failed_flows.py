"""iOS smoke에서 한 번 더 돌릴 Flow를 실패 하나일 때만 고르는지 확인한다."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from maestro_failed_flows import rerun_targets


FLOWS = {
    "01_navigation.yaml": "앱 실행과 네 탭 이동",
    "04_installment.yaml": "신용카드 할부가 저장되고 다음 달 회차가 생긴다",
}


def case(name, status="SUCCESS", failure=None):
    body = f"<failure>{failure}</failure>" if failure else ""
    return f'<testcase id="{name}" name="{name}" classname="{name}" status="{status}"><properties/>{body}</testcase>'


class MaestroFailedFlowsTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.flows = self.root / "flows"
        self.flows.mkdir()
        for file, name in FLOWS.items():
            # 하위 Flow 호출에 같은 키가 있어도 머리말의 이름만 본다.
            (self.flows / file).write_text(
                f"appId: ${{APP_ID}}\nname: {name}\ntags: [smoke]\n---\n- runFlow:\n    file: x.yaml\nname: 무시\n",
                encoding="utf-8",
            )
        self.results = self.root / "results.xml"

    def write_results(self, *cases):
        self.results.write_text(
            "<?xml version='1.0' encoding='UTF-8'?><testsuites><testsuite>"
            + "".join(cases)
            + "</testsuite></testsuites>",
            encoding="utf-8",
        )

    def test_single_failure_returns_its_flow_file(self):
        """실패가 하나면 그 Flow 파일만 고른다."""
        self.write_results(
            case("앱 실행과 네 탭 이동"),
            case("신용카드 할부가 저장되고 다음 달 회차가 생긴다", "ERROR", "Assertion is false"),
        )
        targets, reason = rerun_targets(self.results, self.flows)
        self.assertIsNone(reason)
        self.assertEqual(targets, [self.flows / "04_installment.yaml"])

    def test_two_failures_are_not_rerun(self):
        """둘 이상 실패하면 앱이나 기기 문제일 수 있어 다시 돌리지 않는다."""
        self.write_results(
            case("앱 실행과 네 탭 이동", "ERROR", "Element not found"),
            case("신용카드 할부가 저장되고 다음 달 회차가 생긴다", "ERROR", "Assertion is false"),
        )
        targets, reason = rerun_targets(self.results, self.flows)
        self.assertEqual(targets, [])
        self.assertIn("2개", reason)

    def test_no_failed_case_is_not_rerun(self):
        """명령은 실패했는데 결과에 실패한 Flow가 없으면(드라이버가 먼저 멈춤 등) 다시 돌리지 않는다."""
        self.write_results(case("앱 실행과 네 탭 이동"))
        targets, reason = rerun_targets(self.results, self.flows)
        self.assertEqual(targets, [])
        self.assertIn("실패한 Flow가 없습니다", reason)

    def test_missing_or_broken_results_are_not_rerun(self):
        """결과 파일이 없거나 깨졌으면 다시 돌리지 않는다."""
        targets, reason = rerun_targets(self.results, self.flows)
        self.assertEqual(targets, [])
        self.assertIn("결과 파일을 읽지 못했습니다", reason)
        self.results.write_text("<testsuites>", encoding="utf-8")
        targets, reason = rerun_targets(self.results, self.flows)
        self.assertEqual(targets, [])
        self.assertIn("결과 파일을 읽지 못했습니다", reason)

    def test_unknown_flow_name_is_not_rerun(self):
        """실패한 이름에 맞는 Flow 파일이 없으면 다시 돌리지 않는다."""
        self.write_results(case("없는 Flow", "ERROR", "실패"))
        targets, reason = rerun_targets(self.results, self.flows)
        self.assertEqual(targets, [])
        self.assertIn("없는 Flow", reason)

    def test_real_flow_names_match_their_files(self):
        """저장소의 smoke Flow 이름이 모두 파일로 찾아진다."""
        flows = Path(__file__).resolve().parents[2] / ".maestro/flows"
        for path in sorted(flows.glob("*.yaml")):
            with self.subTest(flow=path.name):
                name = next(
                    line[len("name:"):].strip()
                    for line in path.read_text(encoding="utf-8").splitlines()
                    if line.startswith("name:")
                )
                self.write_results(case(name, "ERROR", "실패"))
                targets, reason = rerun_targets(self.results, flows)
                self.assertIsNone(reason)
                self.assertEqual(targets, [path])


# 가짜 maestro: 호출을 적고, 첫 호출은 --output에 결과를 남기고 실패한다. 다음 호출은 RERUN_STATUS로 끝난다.
FAKE_MAESTRO = """#!/bin/sh
printf '%s\\n' "$*" >> "$MAESTRO_CALLS_FILE"
calls=$(wc -l < "$MAESTRO_CALLS_FILE")
if [ "$calls" -eq 1 ]; then
  while [ $# -gt 0 ]; do
    if [ "$1" = --output ]; then mkdir -p "$(dirname "$2")"; cp "$FIRST_RESULTS" "$2"; fi
    shift
  done
  exit 7
fi
exit "$RERUN_STATUS"
"""


class IosSmokeRerunTest(unittest.TestCase):
    """실제 iOS smoke 스크립트가 실패한 Flow 하나만, 다른 결과 폴더로 다시 돌리는지 본다."""

    def run_suite(self, failed, rerun_status):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        source = Path(__file__).resolve().parents[2]
        for relative in (
            ".github/scripts/maestro-ios-smoke.sh",
            ".github/scripts/maestro_failed_flows.py",
            ".github/scripts/firestore_ping_relay.py",
            "scripts/maestro-smoke.sh",
        ):
            (root / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source / relative, root / relative)
        shutil.copytree(source / ".maestro/flows", root / ".maestro/flows")
        names = [
            next(line[len("name:"):].strip() for line in path.read_text(encoding="utf-8").splitlines()
                 if line.startswith("name:"))
            for path in sorted((root / ".maestro/flows").glob("*.yaml"))
        ]
        first = root / "first.xml"
        first.write_text(
            "<testsuites><testsuite>"
            + "".join(case(name, "ERROR", "실패") if index in failed else case(name)
                      for index, name in enumerate(names))
            + "</testsuite></testsuites>",
            encoding="utf-8",
        )
        binaries = root / "bin"
        binaries.mkdir()
        maestro = binaries / "maestro"
        maestro.write_text(FAKE_MAESTRO)
        maestro.chmod(0o755)
        calls = root / "calls.txt"
        result = subprocess.run(
            ["bash", ".github/scripts/maestro-ios-smoke.sh", "--flows"],
            cwd=root, capture_output=True, text=True, timeout=20,
            env={**os.environ, "PATH": f"{binaries}{os.pathsep}{os.environ['PATH']}", "HOME": str(root),
                 "IOS_SIMULATOR_UDID": "test-device", "MAESTRO_CALLS_FILE": str(calls),
                 "FIRST_RESULTS": str(first), "RERUN_STATUS": str(rerun_status),
                 "MAESTRO_RERUN_PAUSE_SECONDS": "0", "MAESTRO_RELAY_PORT": "0"},
        )
        return result, calls.read_text().splitlines()

    def test_single_failure_is_rerun_alone_into_separate_folder(self):
        """실패가 하나면 그 Flow만 rerun 폴더로 다시 돌리고, 통과하면 성공으로 끝낸다."""
        result, calls = self.run_suite(failed={3}, rerun_status=0)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(calls), 2)
        self.assertIn("test .maestro --include-tags", calls[0])
        self.assertIn("test .maestro/flows/04_installment.yaml --include-tags", calls[1])
        self.assertIn("build/maestro/ios/rerun/results.xml", calls[1])
        self.assertIn("SERVER_VERIFY_TIMEOUT_MS=120000", calls[1])
        self.assertIn("::warning::", result.stdout)

    def test_rerun_failure_fails_the_suite(self):
        """다시 돌려도 실패하면 실패로 끝낸다."""
        result, calls = self.run_suite(failed={3}, rerun_status=5)
        self.assertEqual(result.returncode, 5)
        self.assertEqual(len(calls), 2)

    def test_two_failures_keep_first_status_without_rerun(self):
        """둘 이상 실패하면 다시 돌리지 않고 첫 실행의 종료 코드를 그대로 돌려준다."""
        result, calls = self.run_suite(failed={1, 3}, rerun_status=0)
        self.assertEqual(result.returncode, 7)
        self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()
