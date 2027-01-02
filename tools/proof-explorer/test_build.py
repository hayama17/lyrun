import json
import re
import unittest

import build


class Explorer(unittest.TestCase):
    def test_nested_imports_and_local_names(self):
        files = {
            "proof/linux/model/one.lyr": "let {pub} f := 0\nlet {pub} g := 1",
            "runtime/demo.lyr": (
                "let env.deps.linux.model.one.(f, g)\n"
                "let a := f // g\n"
                "// This comment belongs to b.\n"
                'let b := (a, "g", c)\n'
                "let c := g\n"
            ),
        }
        index = build.definitions(files)
        self.assertEqual(index["native.demo.a"]["refs"], ["model.one.f"])
        self.assertEqual(index["native.demo.a"]["end"], 2)
        self.assertEqual(index["native.demo.b"]["line"], 4)
        self.assertEqual(index["native.demo.b"]["refs"], ["native.demo.a", "native.demo.c"])

    def test_reading_paths_and_embedded_source(self):
        files = build.collect()
        files["runtime/literal.lyr"] = 'let literal := "</script>"'
        html = build.render(files, "")
        match = re.search(r'id="snapshot">(.*?)</script>', html, re.S)
        data = json.loads(match[1])
        self.assertEqual(data["files"], files)
        index = data["entries"]
        self.assertIn("runtime.decisions.rename.may_rename",
                      index["native.child.name.may_i_rename"]["refs"])
        self.assertIn("runtime.decisions.lasting.it_spares_the_maker",
                      index["runtime.linux.on_linux.checked_on_linux"]["refs"])
        for entry in index.values():
            line = files[entry["path"]].splitlines()[entry["line"] - 1]
            self.assertEqual(build.LET.match(line)[1], entry["name"])

    def test_missing_guide_target_fails_the_build(self):
        files = build.collect()
        del files["proof/linux/runtime/decisions/rename.lyr"]
        with self.assertRaisesRegex(ValueError, "may_rename"):
            build.render(files, "")


if __name__ == "__main__":
    unittest.main()
