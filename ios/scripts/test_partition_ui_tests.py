import importlib.util
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).with_name("partition-ui-tests.py")
spec = importlib.util.spec_from_file_location("partition_ui_tests", SCRIPT)
partition_ui_tests = importlib.util.module_from_spec(spec)
spec.loader.exec_module(partition_ui_tests)

TESTS = [
    "BabyTabsUITests/TrackingUITests/testB()",
    "BabyTabsUITests/ChartsUITests/testA()",
    "BabyTabsUITests/TrackingUITests/testA()",
    "BabyTabsUITests/OnboardingUITests/testA()",
    "BabyTabsUITests/SleepPredictionUITests/testA()",
]


def enumeration(enabled, disabled=()):
    """The shape of `xcodebuild -enumerate-tests -test-enumeration-style flat -test-enumeration-format json`."""
    return {"values": [{
        "testPlan": "BabyTabs",
        "enabledTests": [{"identifier": t} for t in enabled],
        "disabledTests": [{"identifier": t} for t in disabled],
    }]}


class PartitionTests(unittest.TestCase):
    def test_shards_cover_every_test_exactly_once(self):
        for total in (1, 2, 3):
            shards = [partition_ui_tests.partition(TESTS, s, total) for s in range(1, total + 1)]
            flat = [t for shard in shards for t in shard]
            self.assertEqual(sorted(flat), sorted(TESTS))
            self.assertEqual(len(flat), len(set(flat)))

    def test_order_of_input_does_not_change_the_shards(self):
        self.assertEqual(
            partition_ui_tests.partition(TESTS, 1, 2),
            partition_ui_tests.partition(list(reversed(TESTS)), 1, 2),
        )

    def test_shards_differ_in_size_by_at_most_one(self):
        sizes = [len(partition_ui_tests.partition(TESTS, s, 2)) for s in (1, 2)]
        self.assertEqual(sizes, [3, 2])


class CommandTests(unittest.TestCase):
    def run_script(self, data, *args):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory, "ui-tests.json")
            path.write_text(json.dumps(data))
            return subprocess.run([sys.executable, SCRIPT, path, *args], capture_output=True, text=True)

    def test_prints_the_shard_one_identifier_per_line(self):
        result = self.run_script(enumeration(TESTS, disabled=["BabyTabsUITests/X/testOff()"]), "2", "2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), [
            "BabyTabsUITests/OnboardingUITests/testA()",
            "BabyTabsUITests/TrackingUITests/testA()",
        ])

    def test_skips_a_class_without_tests(self):
        # xcodebuild lists the shared base class on its own, with no test method under it.
        result = self.run_script(enumeration(TESTS + ["BabyTabsUITests/LocalUITestCase"]), "1", "1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sorted(result.stdout.splitlines()), sorted(TESTS))

    def test_fails_when_nothing_was_enumerated(self):
        result = self.run_script(enumeration([]), "1", "2")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no tests", result.stderr)

    def test_fails_when_a_shard_is_empty(self):
        result = self.run_script(enumeration(TESTS[:1]), "2", "2")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("shard 2 of 2 is empty", result.stderr)

    def test_rejects_a_shard_out_of_range(self):
        result = self.run_script(enumeration(TESTS), "3", "2")
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
