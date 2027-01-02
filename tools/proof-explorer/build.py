"""Build a self-contained reader from this checkout. No Lyren evaluation here."""
import json
from pathlib import Path
import re
import subprocess

from arguments_map import index_proofs

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "out" / "lyrun-explorer.html"
ROOTS = ("proof/linux", "runtime")
LET = re.compile(r"^let (?:\{[^}]+\}\s+)?([a-zA-Z_]\w*)\b(?!\.)")
WORD = re.compile(r"(?<!\.)\b[a-zA-Z_]\w*\b")


def module(path):
    if path.startswith("proof/linux/"):
        return path[len("proof/linux/"):-4].replace("/", ".")
    return "native." + path[len("runtime/"):-4].replace("/", ".")


def imports(header, native):
    """Walk the nested import groups used by lyrun, ignoring core and std."""
    header = re.sub(r"//[^\n]*", "", header)
    for group in re.split(r"(?m)^let env\.", header)[1:]:
        if group.startswith("package."):
            prefix = ["native"] if native else []
            group = group[len("package."):]
        elif group.startswith("deps.linux."):
            prefix = []
            group = group[len("deps.linux."):]
        else:
            continue
        stack = [prefix]
        for token in re.findall(r"[\w.]+\.\(|\)|\w+", group):
            if token.endswith(".("):
                stack.append(stack[-1] + token[:-2].split("."))
            elif token == ")":
                if len(stack) > 1:
                    stack.pop()
            else:
                yield token, ".".join(stack[-1] + [token])


def definitions(files):
    entries = {}
    for path, source in files.items():
        if not re.fullmatch(r"[a-zA-Z0-9_./-]+", path):
            raise ValueError(f"Unsupported module path {path!r}")
        lines = source.splitlines()
        starts = [(i, m[1]) for i, line in enumerate(lines) if (m := LET.match(line))]
        for pos, (i, name) in enumerate(starts):
            end = starts[pos + 1][0] if pos + 1 < len(starts) else len(lines)
            while end > i + 1 and (not lines[end-1].strip() or lines[end-1].startswith("//")):
                end -= 1
            key = module(path) + "." + name
            if key in entries:
                raise ValueError(f"Duplicate definition {key}")
            entries[key] = dict(path=path, line=i+1, end=end, name=name, refs=[])

    for path, source in files.items():
        local = {v["name"]: k for k, v in entries.items() if v["path"] == path}
        if not local:
            continue
        lines = source.splitlines()
        header = "\n".join(lines[:entries[next(iter(local.values()))]["line"]-1])
        names = dict(imports(header, path.startswith("runtime/")))
        names.update(local)
        for key in local.values():
            item = entries[key]
            body = "\n".join(lines[item["line"]-1:item["end"]])
            body = re.sub(r'"(?:\\.|[^"\\])*"|//[^\n]*', "", body)
            targets = {names[w] for w in WORD.findall(body) if w in names}
            item["refs"] = sorted((targets & entries.keys()) - {key})
    return entries


def revision():
    # Don't send users to line numbers that refer to a different checkout.
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=ROOT, text=True,
                                       stderr=subprocess.DEVNULL).strip()
    try:
        return "" if git("status", "--porcelain", "--", *ROOTS) else git("rev-parse", "HEAD")
    except (OSError, subprocess.CalledProcessError):
        return ""


def collect():
    return {p.relative_to(ROOT).as_posix(): p.read_text(encoding="utf-8")
            for folder in ROOTS for p in sorted((ROOT / folder).rglob("*.lyr"))
            if not p.name.startswith(".") and not p.is_symlink()}


def render(files, rev):
    guides = json.loads((HERE / "guides.json").read_text(encoding="utf-8"))
    entries = definitions(files)
    for guide in guides:
        for step in [*guide["steps"], guide["bridge"], {"links": [guide["bridge"]["key"]]}]:
            for key in step["links"]:
                if key not in entries:
                    raise ValueError(f"Update {guide['id']} in guides.json. Missing {key}")
    proofs = index_proofs(files, entries)
    if "runtime.linux.on_linux_call_by_call.lyrun_is_safe" not in proofs:
        raise ValueError("The initial theorem could not be read")
    data = dict(files=files, entries=entries, guides=guides, rev=rev, proofs=proofs)
    html = (HERE / "index.html").read_text(encoding="utf-8")
    for name in ["style.css", "app.js", "map.js", "map.css"]:
        html = html.replace("{{" + name + "}}", (HERE / name).read_text(encoding="utf-8"))
    return html.replace("{{data}}", json.dumps(data, ensure_ascii=False).replace("<", r"\u003c"))


if __name__ == "__main__":
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_text(render(collect(), revision()), encoding="utf-8")
    print(OUTPUT)
