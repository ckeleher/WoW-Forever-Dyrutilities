#!/usr/bin/env python3
"""Package the addon and decide whether it needs a release (Documents/RELEASING.md).

    python Tools/release.py build            write dist/Dyrutilities-<version>.zip
    python Tools/release.py check            does this tree need a release, and is it ready?
    python Tools/release.py notes            print this version's release notes

The zip is built from an allow list, not an exclude list: the TOC, the files the
TOC loads, and LICENSE, all under one Dyrutilities/ folder. A new file in the
repository cannot leak into a download by being forgotten here.

`check` compares those files with the newest vX.Y.Z tag. If none of them changed
there is nothing to release. If any did, the TOC's version must be higher than
that tag's and CHANGELOG.md must have a section for it; otherwise it fails.

Standard library only.
"""
import argparse
import os
import re
import subprocess
import sys
import zipfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

ADDON = "Dyrutilities"
TOC_NAME = ADDON + ".toc"
CHANGELOG = "CHANGELOG.md"
ALWAYS_SHIPPED = ("LICENSE",)
INSTALL_URL = "https://github.com/ckeleher/WoW-Forever-Dyrutilities/blob/main/INSTALL.md"

VERSION_PATTERN = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
TAG_PATTERN = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")


class ReleaseError(Exception):
    """Something that must be fixed before a release can be made."""


def toc_version(toc_text):
    match = re.search(r"^##\s*Version:\s*(\S+)\s*$", toc_text, re.MULTILINE)
    if not match:
        raise ReleaseError("%s has no '## Version:' line" % TOC_NAME)
    version = match.group(1)
    if not VERSION_PATTERN.match(version):
        raise ReleaseError("%s: version %r is not of the form 1.2.3" % (TOC_NAME, version))
    return version


def version_key(version):
    return tuple(int(part) for part in version.split("."))


def toc_files(toc_text):
    """The files the TOC loads, as forward-slash paths."""
    files = []
    for line in toc_text.splitlines():
        entry = line.strip()
        if not entry or entry.startswith("#"):
            continue
        entry = entry.replace("\\", "/")
        # An XML file can pull in further files the TOC never names, which this
        # allow list would silently leave out of the zip.
        if entry.lower().endswith(".xml"):
            raise ReleaseError("%s loads %s: teach Tools/release.py to follow XML "
                               "includes first" % (TOC_NAME, entry))
        files.append(entry)
    return files


def package_contents(read):
    """{path: bytes} of everything in the zip. `read` returns bytes or None."""
    toc = read(TOC_NAME)
    if toc is None:
        raise ReleaseError("%s not found" % TOC_NAME)
    contents = {}
    names = [TOC_NAME] + toc_files(toc.decode("utf-8-sig")) + list(ALWAYS_SHIPPED)
    for name in names:
        data = read(name)
        if data is None:
            raise ReleaseError("%s is needed in the package but does not exist" % name)
        # A Windows checkout may have CRLF where the tag has LF. That is not a
        # change, and a download should be the same wherever it was built.
        contents[name] = data.replace(b"\r\n", b"\n")
    return contents


def read_from_tree(repo):
    def read(name):
        path = os.path.join(repo, *name.split("/"))
        # Exact-case check: Windows would accept a wrongly cased TOC entry that
        # then fails on a Linux build.
        folder = repo
        for part in name.split("/"):
            if not os.path.isdir(folder) or part not in os.listdir(folder):
                return None
            folder = os.path.join(folder, part)
        with open(path, "rb") as handle:
            return handle.read()
    return read


def git(repo, *args):
    return subprocess.run(("git", "-C", repo) + args, capture_output=True)


def read_from_ref(repo, ref):
    def read(name):
        result = git(repo, "show", "%s:%s" % (ref, name))
        return result.stdout if result.returncode == 0 else None
    return read


def latest_release(repo):
    """The highest released version as '1.2.3', or None before the first one."""
    result = git(repo, "tag", "--list", "v*")
    if result.returncode != 0:
        raise ReleaseError("git tag failed: %s" % result.stderr.decode("utf-8", "replace").strip())
    versions = [tag[1:] for tag in result.stdout.decode("utf-8").split()
                if TAG_PATTERN.match(tag)]
    return max(versions, key=version_key) if versions else None


def changelog_section(text, version):
    """The body under '## <version>' (a trailing date is allowed), or None."""
    heading = re.compile(r"^##\s+%s(\s.*)?$" % re.escape(version))
    body = None
    for line in text.splitlines():
        if body is None:
            if heading.match(line):
                body = []
        elif line.startswith("## "):
            break
        else:
            body.append(line)
    if body is None:
        return None
    return "\n".join(body).strip() or None


def release_notes(repo, version):
    path = os.path.join(repo, CHANGELOG)
    if not os.path.isfile(path):
        raise ReleaseError("%s not found" % CHANGELOG)
    with open(path, "r", encoding="utf-8-sig") as handle:
        section = changelog_section(handle.read(), version)
    if section is None:
        raise ReleaseError("%s has no notes under '## %s'" % (CHANGELOG, version))
    return section


def check(repo):
    """Return (needs_release, version, explanation); raise ReleaseError if not ready."""
    current = package_contents(read_from_tree(repo))
    version = toc_version(current[TOC_NAME].decode("utf-8-sig"))
    latest = latest_release(repo)

    if latest is not None:
        released = package_contents(read_from_ref(repo, "v" + latest))
        changed = sorted(name for name in set(current) | set(released)
                         if current.get(name) != released.get(name))
        if not changed:
            return False, version, "nothing in the package changed since v%s" % latest
        if version_key(version) <= version_key(latest):
            raise ReleaseError(
                "the addon changed since v%s (%s) but %s still says %s. Raise "
                "'## Version:' above %s and add a '## <version>' section to %s."
                % (latest, ", ".join(changed), TOC_NAME, version, latest, CHANGELOG))

    release_notes(repo, version)
    return True, version, "v%s is ready to release" % version


def build(repo, out_dir):
    """Write the zip and return its path."""
    contents = package_contents(read_from_tree(repo))
    version = toc_version(contents[TOC_NAME].decode("utf-8-sig"))
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, "%s-%s.zip" % (ADDON, version))
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name in sorted(contents):
            archive.writestr(zipfile.ZipInfo("%s/%s" % (ADDON, name), (1980, 1, 1, 0, 0, 0)),
                             contents[name], zipfile.ZIP_DEFLATED)
    return path


def github_output(**values):
    target = os.environ.get("GITHUB_OUTPUT")
    if target:
        with open(target, "a", encoding="utf-8") as handle:
            for key, value in values.items():
                handle.write("%s=%s\n" % (key, value))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    build_parser = commands.add_parser("build", help="write the zip")
    build_parser.add_argument("--out", default=os.path.join(REPO, "dist"))
    commands.add_parser("check", help="is a release needed, and is it ready?")
    commands.add_parser("notes", help="print the release notes")
    args = parser.parse_args(argv)

    try:
        if args.command == "build":
            print(build(REPO, args.out))
        elif args.command == "check":
            needed, version, explanation = check(REPO)
            print(explanation)
            github_output(release="true" if needed else "false", version=version)
        else:
            toc = read_from_tree(REPO)(TOC_NAME).decode("utf-8-sig")
            print(release_notes(REPO, toc_version(toc)))
            print("\n---\n\nDownload **%s-%s.zip** below, not \"Source code\". "
                  "[How to install or update](%s)." % (ADDON, toc_version(toc), INSTALL_URL))
    except ReleaseError as error:
        print("release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
