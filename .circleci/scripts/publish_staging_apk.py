#!/usr/bin/env python3
"""Upload one signed APK to the optional GitHub staging prerelease."""
import json
import os
import urllib.error
import urllib.parse
import urllib.request


def main():
    token = os.environ.get("GH_TOKEN", "")
    if not token:
        print("GH_TOKEN is not configured; APK remains available in CircleCI artifacts.")
        return

    apk_path = os.environ["APK_PATH"]
    asset_name = os.environ["APK_ASSET_NAME"]
    if not os.path.isfile(apk_path) or os.path.getsize(apk_path) == 0:
        raise RuntimeError(f"APK is missing or empty: {apk_path}")

    owner = os.environ.get("CIRCLE_PROJECT_USERNAME", "abdico21")
    repo = os.environ.get("CIRCLE_PROJECT_REPONAME", "chat")
    tag = "driver-staging"
    api = f"https://api.github.com/repos/{owner}/{repo}"
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "Ethio-Bus-CircleCI-Staging-Release",
    }

    def call(method, url, data=None, extra=None):
        request_headers = dict(headers)
        if extra:
            request_headers.update(extra)
        request = urllib.request.Request(
            url, data=data, headers=request_headers, method=method
        )
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")
            raise RuntimeError(
                f"GitHub API {method} failed ({exc.code}): {detail}"
            ) from exc

    # A private repository can return 404 when GH_TOKEN lacks repository access.
    try:
        call("GET", api)
    except RuntimeError as exc:
        if " (404): " in str(exc):
            raise RuntimeError(
                "GH_TOKEN cannot access the private repository "
                f"{owner}/{repo}. Replace it with a token authorized for this repo "
                "and grant Contents: Read and write. Do not paste the token into logs."
            ) from exc
        raise

    try:
        release = call("GET", f"{api}/releases/tags/{tag}")
    except RuntimeError as exc:
        if " (404): " not in str(exc):
            raise
        payload = {
            "tag_name": tag,
            "target_commitish": os.environ["CIRCLE_SHA1"],
            "name": "Ethio Bus Ride-Sharing - Staging APKs",
            "body": (
                "Staging-only Android builds produced and signed by CircleCI. "
                "Not a production release."
            ),
            "draft": False,
            "prerelease": True,
        }
        try:
            release = call(
                "POST",
                f"{api}/releases",
                json.dumps(payload).encode(),
                {"Content-Type": "application/json"},
            )
        except RuntimeError as create_error:
            if " (404): " in str(create_error):
                raise RuntimeError(
                    "GitHub found the repository but refused release creation (404). "
                    "GH_TOKEN likely lacks Contents: Read and write permission for "
                    f"{owner}/{repo}, or an organization/repository policy blocks it. "
                    "Check the token's repository access and Contents permission."
                ) from create_error
            # A parallel app job may have created the shared prerelease.
            release = call("GET", f"{api}/releases/tags/{tag}")

    for asset in release.get("assets", []):
        if asset.get("name") == asset_name:
            call("DELETE", asset["url"])

    upload_base = release["upload_url"].split("{", 1)[0]
    upload_url = upload_base + "?" + urllib.parse.urlencode({"name": asset_name})
    with open(apk_path, "rb") as apk:
        call(
            "POST",
            upload_url,
            apk.read(),
            {"Content-Type": "application/vnd.android.package-archive"},
        )

    refreshed = call("GET", f"{api}/releases/tags/{tag}")
    uploaded = next(
        (item for item in refreshed.get("assets", []) if item.get("name") == asset_name),
        None,
    )
    if not uploaded:
        raise RuntimeError(f"GitHub release asset {asset_name} was not present after upload.")

    print("GitHub staging release asset uploaded:")
    print(uploaded["browser_download_url"])
    print("Asset size:", uploaded["size"], "bytes")


if __name__ == "__main__":
    main()
