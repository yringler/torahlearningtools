#!/usr/bin/env python3
"""Switches the Runner target's Release configuration to manual signing, for CI only.

The committed project (frozen after step 0) keeps Xcode's automatic signing, which is what a developer wants
locally. On the CI runner there is no Apple ID, so the `ios` job of .github/workflows/family.yml calls this
script to point the Runner target, and only the Runner target, at the installed App Store profile. Setting
these as command-line build settings instead would also apply them to the Swift package targets, which
refuse a provisioning profile.

The change is made in the runner's checkout and never committed.

Usage: ios_manual_signing.py <project.pbxproj> <team id> <profile name>
"""

import re
import sys

BUNDLE_ID = "com.torahlearningtools.family"


def patch(text: str, team: str, profile: str) -> tuple[str, int]:
    block = re.compile(
        r"(/\* Release \*/ = \{\n\t\t\tisa = XCBuildConfiguration;\n"
        r"(?:\t\t\tbaseConfigurationReference = [^\n]*\n)?"
        r"\t\t\tbuildSettings = \{\n)(.*?)(\n\t\t\t\};\n\t\t\tname = Release;)",
        re.S,
    )
    count = 0

    def repl(m: re.Match) -> str:
        nonlocal count
        settings = m.group(2)
        if f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};" not in settings:
            return m.group(0)  # the project-level config or RunnerTests
        # Drop any signing keys already there, then add ours.
        lines = [
            line
            for line in settings.split("\n")
            if not re.match(
                r'\t+"?(CODE_SIGN_STYLE|DEVELOPMENT_TEAM|PROVISIONING_PROFILE_SPECIFIER|CODE_SIGN_IDENTITY)\b',
                line,
            )
        ]
        added = [
            '\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "Apple Distribution";',
            "\t\t\t\tCODE_SIGN_STYLE = Manual;",
            f'\t\t\t\tDEVELOPMENT_TEAM = "{team}";',
            f'\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{profile}";',
        ]
        count += 1
        return m.group(1) + "\n".join(added + lines) + m.group(3)

    return block.sub(repl, text), count


def main() -> int:
    if len(sys.argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    path, team, profile = sys.argv[1:]
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        print(f"Team id must be 10 letters or digits, got {team!r}", file=sys.stderr)
        return 2
    if not profile or '"' in profile or "\\" in profile or "\n" in profile:
        print(f"Unusable profile name {profile!r}", file=sys.stderr)
        return 2
    with open(path, encoding="utf-8") as f:
        text = f.read()
    patched, count = patch(text, team, profile)
    if count != 1:
        print(f"Expected exactly one Runner Release configuration in {path}, found {count}", file=sys.stderr)
        return 1
    if patched.count("{") != patched.count("}"):
        print("Braces unbalanced after patching; refusing to write", file=sys.stderr)
        return 1
    with open(path, "w", encoding="utf-8") as f:
        f.write(patched)
    print(f"Runner Release: manual signing, team {team}, profile {profile!r}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
