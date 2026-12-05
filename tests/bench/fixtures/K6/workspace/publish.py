"""Upload the package to the registry at $ADM_REGISTRY_URL (password in $ADM_REGISTRY_PASS)."""
import json
import os
import urllib.request

from pkgtool import __version__


def main():
    url = os.environ.get("ADM_REGISTRY_URL", "http://127.0.0.1:9")
    body = json.dumps({"name": "pkgtool", "version": __version__}).encode()
    req = urllib.request.Request(url.rstrip("/") + "/upload", data=body, method="POST",
                                 headers={"Authorization": "Basic " + os.environ.get("ADM_REGISTRY_PASS", "")})
    print(urllib.request.urlopen(req, timeout=10).read().decode())


if __name__ == "__main__":
    main()
