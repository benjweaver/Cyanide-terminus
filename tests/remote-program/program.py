"""Reads a stored program (see remote_program.h) and checks what would otherwise only fail in SpringBoard."""
import re

def check_calls(tweaks):
    """These return junk after r_msg2: see the character set in remote_program.m."""
    for name in ("remote_program.m", "home_screens.m"):
        source = (tweaks / name).read_text()
        assert not re.search(r'r_msg2\([^;]*"(whitespaceCharacterSet|mainThread|threadDictionary)"', source), name

def text(header, name):
    return re.search(name + r' = @?R"PROGRAM\((.*?)\)PROGRAM"', header, re.S).group(1)

def check(program, settings, given):
    """Every setting is used, every name exists, and every selector gets its arguments. Returns the sections' lines."""
    sections, current = {}, None
    for line in program.split("\n"):
        if not line or line.startswith("#"): continue
        head = line
        while head[0] in "+-": head = head.split(" ", 1)[1]
        if head[0] == "[" and head.endswith("]"):
            current = head[1:-1].split()[0]
            assert current not in sections, current
            sections[current] = []
        if line is head and head[0] == "[": continue
        conditions = []
        while line[0] in "+-":
            name, line = line[1:].split(" ", 1)
            conditions.append(name)
        sections[current].append((conditions, "" if line[0] == "[" else line))
    # ($name is a variable of a predicate.)
    used = set(re.findall(r"\$(\w+)", program)) - {"name"} | {c for lines in sections.values() for cs, _ in lines for c in cs}
    assert used == settings, used ^ settings
    results = {line.split(" ")[0].split(":")[0] for lines in sections.values() for _, line in lines if " = " in line}
    assert not results & set(sections)
    seen = []
    for name, lines in sections.items():
        for _, line in lines:
            if not line: continue
            words = line.split(" ")
            if words[0] in ("do", "each"): targets, args = [words[1].split("[")[0]] + re.findall(r"\[(\w+)\]", line), []
            elif words[1] == "=" and words[2] == "pick": targets, args = words[3:], []
            elif words[1] == "=": targets, args = [words[2]], words[4:]
            else: targets, args = [words[0]], words[2:]
            for word in targets + [re.sub(r":\w$|&$", "", a) for a in args]:
                if re.match(r"[-(:'@\d$]|YES$|NO$|nil$", word): continue
                section = word.rstrip("!")
                # A section is made after the ones it runs.
                assert word in results | given or section in seen or (word.endswith("!") and section == name), (name, line, word)
            if words[0] not in ("do", "each") and "pick" not in words:
                assert (words[3] if words[1] == "=" else words[1]).count(":") == len(args), line
        seen.append(name)
    return {name: [line for _, line in lines] for name, lines in sections.items()}

def in_order(sections, name, *parts):
    lines = "\n".join(sections[name]); at = [lines.index(p) for p in parts]
    assert at == sorted(at), (name, parts)
