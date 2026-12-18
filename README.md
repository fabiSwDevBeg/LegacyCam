# LegacyCam

LegacyCam turns a jailbroken iPhone into an MJPEG camera for Home Assistant. The iPhone captures JPEG frames. Home Assistant shares the feed with the dashboard, records clips and handles motion detection.

## Install on iOS

Use the feed that matches your device. The packages use the rootful jailbreak layout and require PreferenceLoader and a SpringBoard injection provider that satisfies the `mobilesubstrate` dependency.

| iOS | Binary | Cydia or Sileo source |
| --- | --- | --- |
| 6.1.3 | armv7 | `https://fabiswdevbeg.github.io/LegacyCam/ios6/` |
| 7.1.2 | armv7 | `https://fabiswdevbeg.github.io/LegacyCam/ios7/` |
| 11 and 12 | arm64 | `https://fabiswdevbeg.github.io/LegacyCam/ios11-12/` |

The GitHub Pages sources become available after the release workflow deploys them. The 64-bit build targets arm64 SpringBoard devices. A12 devices that need an arm64e tweak slice have no verified build in this release.

1. Add one source in Cydia or Sileo, then install **LegacyCam**. You can also download the matching .deb from [GitHub Releases](https://github.com/fabiSwDevBeg/LegacyCam/releases), check it against `SHA256SUMS`, transfer it to the device and install it with `dpkg -i`. Install package dependencies first when using `dpkg`.
2. Run `uicache` if the companion app is missing or keeps its previous icon. Respring on iOS 11 or 12 after installing or upgrading the tweak.
3. On iOS 11 or 12, open **LegacyCam**, tap **Request Camera Access** and allow access when prompted. On iOS 6 or 7, LegacyCam starts the capture session directly.
4. Open **Settings → LegacyCam** using the camera icon on the iPhone. Leave **Camera Enabled** on and set a unique **Access token**. Use 16–128 characters drawn from letters, digits and `. _ ~ -`. For example, generate a random value on your computer with `openssl rand -hex 24`.
5. Add the camera in Home Assistant with the iPhone's IPv4 address or LAN hostname and the same token. See the [LegacyCam integration setup](https://github.com/fabiSwDevBeg/LegacyCam_HACS).

If the legacy package manager cannot negotiate HTTPS with Pages, use the direct .deb transfer above. The published feed can also be mirrored to a local web server on a trusted LAN.

## How the connection works

LegacyCam listens on TCP port `8080`. Keep that port on your trusted LAN and use a firewall or VLAN rule to allow the Home Assistant server's address only. The bearer token is carried over HTTP for compatibility with the older devices. Leaving the token empty blocks the network API.

Home Assistant opens one authenticated `GET /stream` connection per device. It requests `Upgrade: legacycam/1` and receives JPEG frames and a small JSON status part every five seconds from the same socket. Torch commands use that socket too. Home Assistant retries with backoff and uses the age of the last JPEG to mark connectivity. The setup wizard can send a short authenticated `/ping` before it starts streaming.

The phone accepts one active stream. A second authenticated stream request receives `409 Conflict` and the existing feed continues. Changing the token disconnects the current stream. Disabling **Camera Enabled** pauses video and idle sleep prevention while the authenticated connection continues to report its status. The iPhone 4 uses a lower capture resolution where available and encodes up to about five frames per second. The server stops JPEG encoding whenever there is no stream client.

## HTTP API

All routes require `Authorization: Bearer <token>`.

| Request | Result |
| --- | --- |
| `GET /ping` | `{"ok":true}` for setup diagnostics |
| `GET /status` | Camera, version, uptime, flash and stream status |
| `GET /stream` | Legacy MJPEG stream, or `101 Switching Protocols` with `Connection: Upgrade` and `Upgrade: legacycam/1` |
| `GET /flash/status` | Current torch availability, state and error |
| `GET /flash/on`, `GET /flash/off` | Accepts a direct diagnostic torch command |

On an upgraded connection, the multipart boundary is `--frame`. Each part includes `Content-Type` and `Content-Length`, followed by the body and CRLF. JPEG parts use `image/jpeg`; heartbeat parts use `application/json`. Send `flash 1\n` or `flash 0\n` for the torch. The following JSON command reply includes `flash_result: true`, the actual torch state and any error. The ordinary MJPEG response contains JPEG parts and returns `503` when capture is unavailable.

## Build locally

Use Theos, ldid, Xcode with `ld-classic`, and the iOS 6.1, 7.1 and 16.5 SDKs. Set `THEOS` to the Theos checkout.

GitHub Actions downloads iOS 6.1 and 7.1 from the public [Sn0wCooder/theos-sdks mirror](https://github.com/Sn0wCooder/theos-sdks) and unpacks the split ZIP archives. It downloads iOS 16.5 from the pinned [Theos SDK release](https://github.com/theos/sdks/releases/tag/master-146e41f). The SDKs installed on your Mac are used for local builds.

```sh
make release-all
```

This produces three labelled packages under `packages/`. Use `make release-ios6`, `make release-ios7` or `make release-ios11` to build one target. The `release-ios11` build targets iOS 11.0 and is packaged for iOS 11 and 12. The `package-ios12`, `release-ios12` and iPhone 5 helper targets remain available for local builds. Release packages use gzip and declare firmware limits.

## Tests

Run the same package check as the release workflow on macOS with the Xcode command line tools. Pass the built `.deb`, its architecture and its minimum iOS version.

```sh
bash tests/check-deb.sh packages/com.fabiswdevbeg.legacycam_1.1.1_iphoneos-arm_ios11-12-arm64.deb arm64 11.0
```

The check verifies the Debian archive layout, binary architectures, deployment targets, code signatures and app and Settings icons.

## Publish the Cydia and Sileo repository on GitHub Pages

The [repository page template](repo/index.html) and its source icons live in this GitHub repository. The [release workflow](.github/workflows/release.yml) builds the three .deb files and publishes them with a SHA-256 manifest. The [Pages workflow](.github/workflows/pages.yml) publishes the landing page and the three APT feeds, including their package files and indexes.

1. In the **LegacyCam** GitHub repository, open **Settings → Pages**. Under **Build and deployment → Source**, select **GitHub Actions**. The workflows are already in the repository. See [GitHub's Pages setup guide](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site#publishing-with-a-custom-github-actions-workflow).
2. Push the changes to `main`. Open **Actions → Build and release iOS packages → Run workflow**, select **main**, and enter the version from [`control`](control) in **release_tag**, for example `1.1.1`. The workflow also accepts `v1.1.1`. For a new version, it builds the selected commit and creates the tag once all packages pass verification.
3. Wait for the GitHub Release and Pages deployment. The site is at [fabiswdevbeg.github.io/LegacyCam](https://fabiswdevbeg.github.io/LegacyCam/). The page has a source URL and a direct .deb download for each supported firmware family. Paste the URL ending in `ios6/`, `ios7/` or `ios11-12/` into the package manager's Sources screen.
4. To deploy again using an existing release, open **Actions → Publish LegacyCam on GitHub Pages → Run workflow** and enter its tag. The iOS repository can be published as soon as its .deb release is ready. If the two HA repositories have published assets for the same tag, Pages hosts those too. Until then, the page links to their GitHub Releases.

If a tagged build failed before creating the release and the workflow has since been fixed, open **Actions → Build and release iOS packages → Run workflow**, select **main**, and enter the existing tag in **release_tag**. This uses the workflow from main and builds the source from the tag.

To sign the APT indexes, provide the repository's `APT_SIGNING_KEY` secret with a dedicated GPG signing key capable of signing unattended. Install the exported `legacycam-archive-key.asc` in the package manager's trust store where signing is required. The Pages feed otherwise relies on HTTPS.

### Preview locally

After `make release-all`, generate and open the same static site locally:

```sh
python3 scripts/build-repo.py packages build/pages v1.1.1 --base-url http://127.0.0.1:8000
python3 -m http.server 8000 --bind 127.0.0.1 --directory build/pages
```

Open `http://127.0.0.1:8000/` on the Mac. To serve a temporary mirror for an iPhone on a trusted LAN, use the Mac's LAN address as the host in both commands. The generated site is under `build/pages/`.

## Diagnostics

On iOS 6 and 7 the launch daemon hosts the camera and webserver directly. On iOS 11 and 12, the tweak hosts both in SpringBoard. The daemon remains registered with launchd.

- iOS camera settings are under **Settings → LegacyCam**. The Home Assistant integration settings are under **Settings → Devices & services → LegacyCam → Configure**.
- A `401` response means the token is unset or did not match. A `409` means the phone already has a stream client. Close the other direct client before connecting from Home Assistant.
- If the phone is reachable but no video appears, check **Camera Enabled** and the camera error in `/status`. On iOS 11 or 12, also check camera permission and respring after installing or updating.
- Check `/var/mobile/Library/Logs/LegacyCam/legacycam-runtime.log` for the rolling camera, permission and HTTP log. The same directory contains the launchd stdout and stderr logs.
