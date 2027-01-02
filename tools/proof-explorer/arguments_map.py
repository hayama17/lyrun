"""Read a small surface fragment of Lyren. Never assign kernel status to a link."""
import re

TOKEN = re.compile(r'//[^\n]*|"(?:\\.|[^"\\])*"|:=|->|[(){}|,:]|[\w.]+|\S')
OPEN = {"(": ")", "{": "}"}


def tokens(source):
    return [(m[0], source.count("\n", 0, m.start())) for m in TOKEN.finditer(source)
            if not m[0].startswith("//")]


def groups(stream, close=""):
    """A group is a tuple (opening token, line, children). Other tokens are leaves."""
    result = []
    for word, offset in stream:
        if word in (")", "}"):
            if word != close:
                raise ValueError("unbalanced delimiter")
            return result
        inner = groups(stream, OPEN[word]) if word in OPEN else []
        result.append((word, offset, inner))
    if close:
        raise ValueError("missing delimiter")
    return result


def split(items, sep):
    parts = [[]]
    for item in items:
        if item[0] == sep:
            parts.append([])
        else:
            parts[-1].append(item)
    return parts


def spelling(items):
    return " ".join(w + spelling(rest) + OPEN[w] if w in OPEN else w
                    for w, _, rest in items).replace(" ,", ",").replace(" .", ".")


def signature(items):
    """Keep explicit data binders separate from anonymous arrow arguments."""
    parts = split(items, "->")
    slots = []
    for part in parts[:-1]:
        if not part:
            return None
        if part[0][0] != "∀":
            slots.append(dict(need=spelling(part)))
            continue
        for bracket, _, group in part[1:]:
            if bracket == "{":
                continue
            pieces = split(group, ":")
            if bracket != "(" or len(pieces) != 2 or not pieces[0]:
                return None
            for word, _, _ in pieces[0]:
                if not word.isidentifier():
                    return None
                slots.append(dict(param=word, need=spelling(pieces[1])))
    return dict(slots=slots, result=spelling(parts[-1]))


def declaration(source):
    try:
        items = groups(iter(tokens(source)))
    except (ValueError, RecursionError):
        return None
    parts = split(items, ":=")
    if len(parts) != 2 or not parts[1]:
        return None
    header, body = parts
    typed = split(header, ":")
    if len(typed) != 2:
        return None
    # A useful index of candidates, not a definitional test for being a theorem.
    if body[0][0] not in {"opaque", "refl"}:
        return None
    sig = signature(typed[1])
    if sig is None or not sig["result"]:
        return None
    return sig, body


def application(items, names, proofs, first_line):
    """Recognise a fully applied theorem at the head of a simple expression."""
    while len(items) == 1 and items[0][0] == "(":
        items = items[0][2]
    if not items:
        return None
    target = names.get(items[0][0])
    if target not in proofs:
        return None
    params = proofs[target]["slots"]
    args = [t for t in items[1:] if t[0] != "{"]
    if len(params) != len(args):
        return None
    if any(not (w == "(" or re.fullmatch(r"[\w.]+", w)) for w, _, _ in args):
        return None
    pairs = []
    for pos, (param, arg) in enumerate(zip(params, args)):
        if "param" in param:
            continue
        detail = [arg] if arg[0] != "(" else arg[2]
        pair = dict(pos=pos, given=spelling(detail))
        nested = application(detail, names, proofs, first_line)
        if nested:
            pair["via"] = nested
        pairs.append(pair)
    return dict(rule=target, line=first_line + items[0][1], pairs=pairs)


def index_proofs(files, entries):
    proofs, bodies = {}, {}
    for key, entry in entries.items():
        if not entry["path"].startswith("proof/linux/"):
            continue
        source = files[entry["path"]].splitlines()[entry["line"]-1:entry["end"]]
        found = declaration("\n".join(source))
        if found:
            proofs[key], bodies[key] = found

    for key, body in bodies.items():
        entry = entries[key]
        names = {entries[k]["name"]: k for k in entry["refs"] if k in proofs}
        used = {}

        def visit(items):
            for word, offset, group in items:
                if word in names:
                    used.setdefault(names[word], entry["line"] + offset)
                if group:
                    visit(group)

        visit(body)
        proof = proofs[key]
        proof["uses"] = used
        # Pattern matches and eliminators get reference links only. Do not invent
        # a mapping of premises for something this small reader cannot parse.
        parts = split(body, "->")
        if len(parts) == 2 and [t[0] for t in parts[0][:2]] == ["opaque", "|"]:
            rule = application(parts[1], names, proofs, entry["line"])
            if rule:
                proof["application"] = rule
    return proofs
