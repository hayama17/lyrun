import json
import re
import unittest

import build
from arguments_map import index_proofs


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

    def test_which_proof_supplies_which_premise(self):
        files = build.collect()
        proofs = index_proofs(files, build.definitions(files))
        root = proofs["runtime.linux.on_linux_call_by_call.lyrun_is_safe"]
        call = root["application"]
        self.assertEqual(call["rule"], "runtime.safe_call_by_call.tasks_are_safe")
        nested = call["pairs"][1]["via"]
        self.assertEqual(nested["rule"], "runtime.always_safe.always_safe")
        slots = proofs[nested["rule"]]["slots"]
        self.assertEqual(
            [(slots[p["pos"]]["need"].split()[0], p["via"]["rule"].split(".")[-1])
             for p in nested["pairs"]],
            [("ordinary", "linux_is_ordinary"), ("confining", "linux_confines"),
             ("looking", "linux_looks_back"), ("sparing", "both_are_spared")],
        )
        self.assertEqual([p["given"] for p in call["pairs"][-2:]], ["ok", "past"])
        self.assertIn("runtime.decisions.lasting.it_lasts",
                      proofs[nested["pairs"][2]["via"]["rule"]]["uses"])

    def test_unknown_call_shape_has_no_argument_mapping(self):
        files = {"proof/linux/model/test.lyr": (
            "let f : a -> b -> c := opaque | x y -> refl\n"
            "let g : a -> b -> c := opaque | x -> f x\n"
            "let h : a -> c := opaque | x -> (x, x) // f x x\n"
        )}
        proofs = index_proofs(files, build.definitions(files))
        self.assertNotIn("application", proofs["model.test.g"])
        self.assertEqual(proofs["model.test.h"]["uses"], {})

    def test_missing_guide_target_fails_the_build(self):
        files = build.collect()
        del files["proof/linux/runtime/decisions/rename.lyr"]
        with self.assertRaisesRegex(ValueError, "may_rename"):
            build.render(files, "")


if __name__ == "__main__":
    unittest.main()
