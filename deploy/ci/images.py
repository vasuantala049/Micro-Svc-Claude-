#!/usr/bin/env python3
"""Read and write images-<env>.yaml, which maps each service to an image digest and source commit.

images.py list FILE
images.py get  FILE SERVICE commit|digest
images.py set  FILE SERVICE COMMIT DIGEST
"""
import re
import sys

ENTRY = re.compile(r'^  ([a-z]+):\n    commit: "([0-9a-f]*)"\n    digest: "([a-z0-9:]*)"\n', re.M)


def main(argv):
    action, path = argv[0], argv[1]
    with open(path, encoding="utf-8") as f:
        text = f.read()
    images = {m[1]: {"commit": m[2], "digest": m[3]} for m in ENTRY.finditer(text)}
    if not images:
        sys.exit(f"{path}: no images found; the format has changed")
    if action == "list":
        print("\n".join(images))
        return
    service = argv[2]
    if service not in images:
        sys.exit(f"{path}: unknown service {service}")
    if action == "get":
        print(images[service][argv[3]])
    elif action == "set":
        commit, digest = argv[3], argv[4]
        if not re.fullmatch(r"[0-9a-f]{40}", commit) or not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
            sys.exit(f"invalid commit or digest for {service}")
        new = f'  {service}:\n    commit: "{commit}"\n    digest: "{digest}"\n'
        text = ENTRY.sub(lambda m: new if m[1] == service else m[0], text)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    main(sys.argv[1:])
