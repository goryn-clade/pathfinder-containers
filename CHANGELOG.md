# Changelog

## v3.0.2

### Upgrade notes

- **On the host, `./logs` and its files are now owned by UID 65534.** The WebSocket server runs as `nobody` (containers #131). Root-owned files from older versions are handed over on the next start. No manual step.
- **Users behind one shared IP share the new nginx rate limits** (containers #135). Tune them in `static/nginx/nginx.conf` and `site.conf` if needed.
- **K162 signatures saved before this update show no type** until you set it again (pathfinder #261).
- **The first login after the upgrade logs one JWKS warning** in the SSO log, for the key cache written by the old version (pathfinder #286).
- **Outside containers, set `URL` in `environment.ini`.** The default no longer names the original author's site (pathfinder #318). Container deployments already set it.
- **Existing databases lack the 8 Trailblazer stargate rows.** Import `eve_universe.sql` again, or insert the rows by hand, before you press "Build system neighbours" in `/setup` (pathfinder #270).
- **Forks with their own Sass** need namespaces on variables, for example `colors.$gray` (pathfinder #285).
- **Pull the new Traefik image**, and if you copied `compose.yml`, add the `--global.aliasHeadersStrategy=delete` flag (containers #148, see Security).
- **`--build-arg PHP_VERSION` no longer does anything** (containers #152, see Images).
- **`/setup` shows two `map` table column differences** until you update the schema there (pathfinder #325).

### Security

- **Character switches need a CSRF token** (pathfinder #280, #309, containers #130, #138).
  - Login page: the switch to a character saved in a login cookie was a `GET /sso/login?cookie=` link, so a link on another site could switch a logged-in user to another of their own characters. It is now a POST with a CSRF token. A GET goes back to the login page without switching. The admin panel and the switch share one session token, which is renewed at login.
  - Map page: `GET /sso/requestAuthorization?characterId=N` switched characters without a CSRF check. The "switch" and "new tab" buttons now send a POST with the session token. A GET switches only when the browser marks it as a same-origin navigation (Fetch Metadata), so "Open link in new tab" and middle-click still work. Any other GET only redirects to EVE SSO. A POST with a missing or stale token returns to the map with "Character switch failed (request expired)".
  - `static/pathfinder/routes.ini` adds `POST /sso/login` and the map page POST route. The static routes file replaces pathfinder's own, so without them the switch returns 404.
- **Logout revokes the ESI refresh token at CCP** (pathfinder #281). Before, Logout ended only the Pathfinder session, and the refresh token stayed valid at CCP. This is best effort: if CCP does not answer within 3 seconds or returns an error, Pathfinder writes one line to the SSO log and the logout completes as before. A character logged in on another device keeps working until its access token expires, then needs a new SSO login.
- **The cached CCP JWKS is signed** (pathfinder #286). Pathfinder caches CCP's SSO public keys in Redis for an hour. The cache entry now carries an HMAC made with a key derived from `TOKEN_ENCRYPTION_KEY`, so a key swapped in through Redis is rejected: Pathfinder logs a warning and fetches the keys from CCP again. No new setting.
- **Account calls check the full login** (pathfinder #287). `saveAccount`, `deleteAccount` and `openIngameWindow` only checked that the session had a character. They now run the same checks as the other API calls: the login timer, ban, kick and the allowlist.
- **Generic API route takes only plain controller names** (pathfinder #288, #310). `/api/<controller>/<action>` could reach the REST controllers through an encoded backslash (`/api/Rest%5CSignature/delete`). The controller name must now be letters only and name an existing API controller, or the request gets a 404. An unknown controller, or an abstract one under `/api/rest/`, also gets a 404 instead of a 500.
- **Corporation admins cannot kick or ban other admins** (pathfinder #293). A corp admin (manager) could kick or ban any character in their corporation, including admins and other managers. They may now act only on characters without an admin role. The admin page disables those buttons, and the server refuses such a request and logs it in `admin.log`.
- **Map rights are checked for the map type that is saved** (pathfinder #295). A map create or edit request with both `type` and `typeId` was checked against one type and saved as the other. A character with no alliance could create an alliance map with no access, and a type change could skip the map delete right. The server now keeps one map type per request.
- **A character with no alliance cannot create or import alliance maps** (pathfinder #275). The map was saved without alliance access, so nobody could see it. Creating, importing or switching to an alliance map now needs an alliance.
- **The setup token stays out of URLs and logs** (pathfinder #292, containers #134). Setup actions (create DB, setup tables, fix columns, flush Redis, delete files, clear authentication data) put the token in the query string, so nginx wrote it into `docker logs`. They are now POST forms with the token in the body, and the page redirects back to the action's section afterwards, so a refresh does not repeat it. A GET with `?action=…` returns 405. The static `routes.ini` now has `GET|POST @setup`.
- **The setup API stops when setup is off** (pathfinder #276). With `SETUP_ENABLED` off, `/setup` returned 404, but a browser that had loaded it earlier could still pause and run cron jobs and build indexes through `/api/Setup/*`. The setup API now returns 404 whenever setup is off.
- **Pages escape values they printed as raw HTML.** `/setup` escapes directory paths, environment values and WebSocket server values (pathfinder #296). The error page at `DEBUG = 3` escapes the debug trace, which can hold request data (pathfinder #277). Select2 dropdowns escape option text, and the custom dropdown templates escape each name and label (pathfinder #290).
- **Field allowlists on the last two model `copyfrom()` calls** (pathfinder #282). The ESI type import (`TypeModel`) and the login cookie insert now name the fields they set, like every other model.
- **A system can join only a group on its own map** (pathfinder #272). The system update took any `groupId` from the request, so a user who could edit a system could attach it to a group on a map they had no access to, and see that group's label and position. Any other `groupId` is now ignored, and the rest of the update still applies.
- **Connection scope and endpoint types are allowlisted** (pathfinder #273). The scope must be `wh`, `stargate`, `jumpbridge` or `abyssal`; any other value is ignored. Endpoint types keep only `bubble`. Existing connections are not changed.
- **Map limits apply when maps are created or imported** (pathfinder #274). The per-owner limit (`max_count`: by default 3 private, 5 corporation, 4 alliance) only decided which maps the list showed. Creation and import now refuse a new map once the limit is reached, with a message to delete a map first.
- **Rally pokes are limited per account** (pathfinder #291, containers #133). One member could send any number of rally point pokes to the map's Slack or Discord channel. Each account may now send 5 pokes in 5 minutes, across all its characters, systems and maps. `RALLY_POKE_LIMIT` and `RALLY_POKE_PERIOD` (seconds) in `[PATHFINDER.NOTIFICATION]` of `pathfinder.ini` set the limit; `0` turns it off. The limit needs Redis as the cache. A poke over the limit sends nothing and shows a warning.
- **PHP logs the real client IP** (containers #132). nginx passes PHP an empty `Client-IP` and sets `X-Forwarded-For` to the address it trusts after `real_ip`, so clients cannot fake the IP in map history logs.
- **nginx rate-limits pages, SSO and setup, and caps WebSocket connections** (containers #135). A new `pages` zone allows 10 requests a second per client IP, with a burst of 20, on pages, `/sso/` callbacks and `/setup`. Static files and `/api/` are not in it; the `api` zone is unchanged. `/ws/map/update` allows 10 open connections per client IP. Over a limit, nginx answers 429.
- **Traefik v3.6.1 → v3.7.20** (containers #148). Traefik bumped from v3.6.1 to v3.7.20, the newest v3.7 patch. v3.6 gets no more patches. This fixes critical CVEs in OpenSSL (CVE-2026-31789), gRPC (CVE-2026-33186) and Go TLS (CVE-2025-68121) in the bundled image, and avoids CVE-2026-88007 in v3.6.25. Trivy finds no fixable critical or high issues in v3.7.20. `compose.yml` also sets `--global.aliasHeadersStrategy=delete`: Traefik now drops request headers such as `X_Forwarded_For` that PHP would read as a header Traefik sets. If you copied `compose.yml`, add that flag to the `traefik` command. Then run `docker compose pull traefik && docker compose up -d traefik`.
- **Library security updates** (pathfinder #365, websocket #6, #13). `guzzlehttp/guzzle` is now 7.19.1 and `guzzlehttp/psr7` 2.13.8 in the app. In the WebSocket server, `symfony/routing` and `symfony/http-foundation` are now 6.4.53 and `guzzlehttp/psr7` 2.13.8. This clears the advisories published against the old versions.
- **Composer comes from the official image** (containers #153). the image build now copies Composer from the official `composer:2` image. Until now it downloaded the installer from getcomposer.org and ran it without checking it.
- **`SECURITY.md` in both repos** (containers #149, pathfinder #343). `SECURITY.md` in pathfinder and pathfinder-containers. Report security problems in private through GitHub's "Report a vulnerability" form. Only the newest 3.x release gets security fixes; 2.x is end of support.

### Fixes

- **Login 500 when the SSO token has one scope or none** (pathfinder #260, goryn-clade/pathfinder#257). CCP sends the token's `scp` claim as a string for one scope and leaves it out for none. `scp` is now always read as an array, and the checks also handle rows already saved as a string or `NULL`.
- **Switching to another of your characters could log other map tabs out with a 403** (pathfinder #312). The session id was replaced on every switch; it is now replaced only when a different user logs in.
- **K162 signature types saved as the wrong type** (pathfinder #261). Each K162 option in the signature type list got a running number as its value, and that number changed between openings of the list. A saved K162 could show the wrong label or none after reload, and the mass sync sent the number to ESI as a type ID (404). K162 options now have fixed values, and the mass sync only uses wormhole types from the local database.
- **Signature type dropdown needed two clicks in Firefox** (pathfinder #269, goryn-clade/pathfinder#267). A guard against an accidental pick on the opening click also cancelled the user's first real click. It now ignores only a mouse selection that did not start on an option. Keyboard selection is never blocked.
- **Route panel found no route to Jita until route settings were saved** (pathfinder #268, goryn-clade/pathfinder#266). The panel now starts from the same defaults as the settings dialog (every option on). Saving route settings now recalculates all routes in the panel.
- **Thera and Turnur panels** (pathfinder #313, #321). The type column showed "undefined" for wormholes whose security label has a suffix, such as `C1/2/3 (unknown)`. The panels also showed one row per pair of systems, so two connections between the same systems shared one row and a refresh reported a change that did not happen. Each EVE Scout connection and each mapped connection now has its own row.
- **Map import is all-or-nothing per map** (pathfinder #289). Each imported map is saved in one database transaction. Bad data (a connection that names a system not in the file, a string `status`) used to give a 500 and leave a map behind with no access rows. Now nothing from that map is saved, and the import form shows "Map not imported: ..." with the reason.
- **Map import file info failed in Firefox** (pathfinder #311). Choosing a file threw an error and the file info line did not show. It now uses the standard `File.lastModified`.
- **A new map's tab no longer disappears after creation** (pathfinder #298). A map update that started before the map was created returned without it, so the tab vanished with a "Map removed" warning. A map created on this client now stays until an update lists it, or 10 seconds pass.
- **Creating a map showed two success notices** (pathfinder #316). The creating client now shows only "Map settings"; other clients still see "Map added".
- **Saves that change nothing no longer update the map** (pathfinder #294, #315, #319). A value the server refuses (such as a connection `scope` sent by hand) set a new `updated` time, wrote a log entry and broadcast the map. `updated` is now set only when a stored value really changes. Saving a connection or system with no change (for example dropping a system at the same spot) no longer sends the whole map to every connected client.
- **Table redraw during a row flash** (pathfinder #320). A redraw while a row was still flashing, for example after changing a connection's EOL status, logged "Invalid status: undefined" in the console and restarted the flash.
- **Firefox logged "initMouseEvent() is deprecated"** on the map page (pathfinder #314). The bundled jsPlumb now uses the `MouseEvent` constructor.
- **Setup cron Pause and Execute returned 500 without a job name** (pathfinder #283). They now return an empty result, the same as for an unknown job.
- **The error page broke on Pathfinder's own exceptions** with "Array to string conversion" (pathfinder #277). Their traces now show as lines.
- **Trailblazer stargates are back in `eve_universe.sql`** (pathfinder #270). The 8 gate rows for Ahbazon - Hykkota, Pakhshi - Irgrus, Eggheron - Kenninck and F7-ICZ - Saminer were lost when the patch SQL files were merged into the dump. Routes still worked, but "Build system neighbours" in `/setup` would drop the 4 connections. Values come from ESI.
- **Static data import with no row ids built invalid SQL** (pathfinder #271). `importStaticData()` now skips its delete step when no imported row has an id. Only built-in seed data uses this method, so no user saw it.
- **ESI client crash on invalid UTF-8 in an error message** (esi #8), for example cURL error text. The fallback error response now replaces the bad bytes instead of throwing.
- **Old HTML templates after an upgrade** (containers #143). after an upgrade, browsers could keep old HTML templates from `public/templates/` for hours or days, because nginx sent them without a cache header. On v3.0.2 an old login page template made the portrait click send a GET, and the character switch failed with "request expired". nginx now sends `Cache-Control: no-cache` for templates, as for JS and CSS. Browsers that cached a template before this keep it until it expires; clearing the browser cache fixes it at once.
- **404s for icons at the site root** (containers #146). `/favicon.ico`, `/apple-touch-icon.png`, `/apple-touch-icon-precomposed.png` and `/browserconfig.xml` at the site root returned 404. Browsers that read the page were not affected, but bots, crawlers, link-preview services, iOS and Windows ask for these files at the root directly, and each request logged a 404. nginx now serves them from `/favicon/` at the root too.
- **Missing images and link previews** (pathfinder #327). Discord and Slack link previews had no image, because `og:image` pointed at a logo that no longer exists. It now points at the logo in the current version's image folder. Also fixed: tables with sortable headers, and two notification and system-link icon defaults, no longer request images that do not exist (404s in the logs). Removed: the unused landing page carousel and its demo map template, and two unused CSS rules that pointed at missing spinner images. Also fixed: the Windows tile config (`browserconfig.xml`) pointed at images in the wrong folder, and no page linked to it.
- **Drifter systems by J-code** (pathfinder #341). the add-system search now finds the five drifter wormhole systems by their J-code (for example `J055520` finds Sentinel MZ). The system keeps its ESI name.
- **Map user list error with two characters in one system** (pathfinder #328). the map user list no longer fails with an error when two characters on the same map are in the same system. Until now, `updateUserData` returned 500 and the map stopped showing who is in which system.
- **Error on signature history restore** (pathfinder #332). restoring a signature history entry (undo in the signature module) no longer fails with an error. Until now, `PUT /api/rest/SignatureHistory` returned 500 because it read a connection field that history entries do not store. The restore also keeps each signature's connection link.
- **Killboard polling after logout** (pathfinder #333). the killboard module kept polling `/api/Killboard/*` after the session ended, so a browser left open after a logout sent hundreds of requests that all returned 403. The module now stops polling on a 401 or 403 and leaves the logout to the normal flow. Network errors and 5xx responses still retry with backoff.
- **WebSocket handshake without an Origin header** (websocket #5). a WebSocket handshake without an `Origin` header (scanners, non-browser clients) logged `Warning: Undefined array key 0` from Ratchet's `OriginCheck` before the 403. It now gets the 403 with no warning.
- **Tracking error when two requests add one system** (pathfinder #337). map tracking no longer fails with an error when two requests add the same new system to a map at the same time, for example two characters jumping into the same new system. Until now the second request returned 500 from `updateUserData` (`Duplicate entry ... for key 'system___mapId__systemId'`). It now uses the system the first request saved and adds the connection as normal.
- **Signature undo failed after a page load** (pathfinder #338). signature undo (the undo button in the signature module) failed with `newProcess is not a function` on the first signature table after a page load, so no restore request was sent. Switching to another system and back was the workaround. Undo now works at once, and the table lock is released even when the restore request fails. Deleting a selected signature uses the same fix.
- **Table locks were shared between tables** (pathfinder #339). the table lock and loading icons of DataTables (signature tables, signature reader, stats) were shared: a lock started on one table could show on another, and one table's lock could block or skip updates on another, including after switching systems. Each table now keeps its own lock and loading state, and the process methods exist on every table from page load. This is the root-cause fix for the signature undo error on the first table after a page load.
- **Error on saving Account settings** (pathfinder #342). saving Account settings no longer fails with an error for a character without an alliance, or without the corporation share right. Until now, `POST /api/User/saveAccount` returned 500 because the form omits the sharing checkboxes it does not draw. A missing sharing setting now means no change.

### Changes

- **Links point at goryn-clade** (pathfinder #308, #322, containers #137). The default `REPO` and `CONTACT` in `pathfinder.ini` (login page, `/setup`, the page's JSON-LD) and the Composer and npm package metadata name goryn-clade. The original author credit stays. Wiki links still point at the exodus4d wiki, where the pages exist; the gulp help links to `Gulp.Js`.
- **No original site URL in the defaults** (pathfinder #318). The default production `URL` in `environment.ini` is now built from the request scheme and server name. The Sass banner in the built CSS names goryn-clade/pathfinder.
- **`.htaccess_HTTP` no longer sets a PHP error log path** (pathfinder #308). Its `php_value error_log` line pointed at the original author's server. Apache users who relied on it should set their own path.
- **`composer-dev.json` is removed** (pathfinder #308). It no longer worked. The pathfinder_esi README now describes a Composer `path` repository instead (esi #9).
- **Less console noise in the map client** (pathfinder #284). Info lines that traced normal use no longer appear in the browser console. Warnings and unusual conditions are still logged.
- **`SLOW_REQUEST` removed** from the static `pathfinder.ini` (containers #139). The app dropped the slow request log, so the key did nothing.
- **New maps allow unknown systems and granular K162** (pathfinder #325). new maps now start with "allow unknown systems" and "granular K162" turned on, as "allow groups" already was. Existing maps keep their settings, and map owners can turn each option off in map settings. Admins: `/setup` shows two `map` table column differences until you update the schema there.

### PHP 8.5 and dependencies

- **pathfinder_esi `v3.0.2`** (pathfinder #279, #324, #395; pinned exactly). Guzzle's deprecated `Utils::jsonDecode()` and `jsonEncode()` are replaced by `json_decode()` and `json_encode()` (esi #7), and the UTF-8 fix above (esi #8).
- **monolog/monolog 2 → 3** (pathfinder #317). Log output (files, WebSocket, Slack and Discord webhooks) is unchanged.
- **ReactPHP deprecations.** The app's socket client uses `Loop::get()` instead of `EventLoop\Factory` (pathfinder #262). The WebSocket server does the same, uses `Socket\SocketServer`, and stops using `SplObjectStorage` methods and null array keys that PHP 8.5 deprecates (websocket #4).
- **league/html-to-markdown 5.0.2 → 5.2.7** (pathfinder #299, #394). Includes fixes for slow conversion of crafted HTML (GHSA-4xjf-2r66-5r28, GHSA-h3wg-gqjr-jjmw) and for six advisories published on 22 Dec 2026, such as unescaped HTML in converted output (GHSA-rp97-j6m3-6p48) and memory use from nested headings (GHSA-92qr-wh4p-255f). Pathfinder uses it for rally point webhook messages.
- **xfra35/f3-cron 1.2.1 → 1.3.0** (pathfinder #300). Fixes an uncaught exception in cron expression parsing on PHP 8.3.

### Images

- **PECL extensions pinned:** redis 6.3.0 and igbinary 3.2.17RC1 (containers #127; `PECL_REDIS_VERSION`, `PECL_IGBINARY_VERSION` in `pathfinder.Dockerfile`). Before, a rebuild could pick up a newer version without notice. v3.0.1 already ships these versions. igbinary stays on 3.2.17RC1 (PECL lists it as stable) because 3.2.16 does not build on PHP 8.5.
- **`pf-websocket` upgrades its Alpine packages** (containers #136). It kept the packages of its `php:*-cli-alpine` base, including `brotli-libs` 1.2.0-r1 (CVE-2026-111497); it now ships 1.2.1-r0. The WebSocket server could not reach the bug, but scanners flagged the image.
- **Tag builds rebuild the final stage without cache** (containers #140). Published images could carry old Alpine packages because the build cache reused the `apk upgrade` layer.
- **`pf-socket` runs as `nobody` (UID 65534), not root** (containers #131). A new entrypoint, `static/websocket/entrypoint.sh`, starts as root, gives `./logs` to `nobody`, then starts the server with `su-exec`. Ports 8020 and 5555 are unchanged.
- **PHP version is on the `FROM` lines** (containers #152). the PHP version is now written on the `FROM` lines of `pathfinder.Dockerfile` and `pf-websocket.Dockerfile`, so Dependabot can see it. `--build-arg PHP_VERSION=...` no longer does anything: edit both `FROM` lines to try another PHP release. Dependabot now also watches the images in the compose files. It offers PHP patch releases only, and no MariaDB or Valkey major upgrades.

### arm64 images

- **The `pathfinder` and `pf-websocket` images are published for `linux/amd64` and `linux/arm64`** (#99), so the stack runs on a Raspberry Pi 4/5 or an ARM VPS. All base images (`php`, `composer`, `mariadb`, `valkey`, `traefik`) are official multi-arch images now, so the Dockerfiles are unchanged. The publish workflow builds each platform on a native GitHub runner (`ubuntu-24.04`, `ubuntu-24.04-arm`) and joins them into one multi-arch tag. Under QEMU emulation the arm64 build took 37 minutes, mostly compiling `intl`. Each image and platform has its own build cache.
- **Manual workflow runs no longer tag images.** Tags come only from a `v*` tag. Before, running the workflow by hand on `master` would have published `:latest`. A manual run on a branch now builds both platforms and does a dry-run merge, which tests the workflow without touching any tag.

### nginx and browser caching

- **Pre-compressed JS and CSS** (containers #128). nginx sends a Brotli (`.br`) or gzip (`.gz`) copy of the built JS and CSS instead of compressing them on every request. The image build makes the copies fresh; Brotli comes from Alpine's `nginx-mod-http-brotli`. Other responses are still gzipped on the fly.
- **JS and CSS are revalidated on every page load** (`static/nginx/site.conf`). They were cached for 5 days, but their URL (`public/js/v<VERSION>/...`) only changes with `VERSION`, so after a beta or a redeploy browsers kept running the old code until the cache expired or a hard refresh. nginx now sends `Cache-Control: no-cache`: browsers keep their copy and get a `304` while it is unchanged, so only changed files are downloaded again. Images keep the 5-day cache.

### Documentation

- **README: three new sections** (containers #129). "Running behind your own reverse proxy" (drop Traefik, publish `pf` on `127.0.0.1:8000`, nginx example with WebSocket upgrade). "Changing PHP settings" (mount `config/php/zzzz-local.ini`, no rebuild). "Passwords that contain `$`" (Compose expands `$` in `.env` unless the value is in single quotes or written as `$$`).

### Asset build dependencies (build only)

- **gulp 4 → 5, gulp-imagemin 7 → 9 (with svgo), sass 1.62 → 1.106** (pathfinder #258). gulp 5 reads files as UTF-8 unless told otherwise: the image tasks and `task:renameJsDest` now pass `encoding: false`, or image resizing hangs and the `.js.gz`/`.js.br` copies are corrupt. `ini`, `lodash.merge` and `minimist` are now declared.
- **Assets build on Node 24** (`gulp.Dockerfile`, `build-assets.sh`; was Node 18). Builds need Node 22 or later.
- **WebP images built with sharp instead of imagemin** (pathfinder #263), with the same quality settings. This removes the imagemin download chain behind most Dependabot alerts, including `decompress` (critical). The WebP output is byte-identical.
- **gulp-sourcemaps replaced by a small helper in `gulpfile.js`** (pathfinder #264). gulp-sourcemaps 3 is unmaintained. A production build is byte-identical.
- **Unused build packages removed** (pathfinder #265): `babel` 6, `gulp-uglify`, `slash` and `node-notifier`. The build now logs "JS build done" / "CSS build done" instead of desktop notifications.
- **Sass on the module system and the modern Sass API** (pathfinder #285). gulp-sass 5 → 6 and fancy-log 1 → 2. The `sass/` sources use `@use` instead of `@import`. The built CSS is unchanged apart from colour notation and one duplicated block of gallery rules.
- **ini 1 → 7, gulp-filter 7 → 10, gulp-autoprefixer 8 → 10, pretty-bytes 5 → 7** (pathfinder #305, #307). The last three are ESM-only. Build output is byte-identical.

### Static analysis tooling (dev only)

- **PHPStan, PHPCS and Rector work again, for PHP 8.5** (pathfinder #259). Their configs used to sit here and were deleted in May, which broke pathfinder's `composer phpstan|phpcs|rector` scripts. They now live in the pathfinder repo, with the F3 stubs, so the unused `stubs/` folder is removed here. PHPStan level 8 with `phpVersion: 80500` and deprecation rules, PHPCompatibility 10 with `testVersion` 8.5-, Rector's PHP 8.5 set (dry run). Tools: PHPStan 2.3, Rector 2.7, PHP_CodeSniffer 4, PHPCompatibility 10.0.0-alpha2 (9.3 had no checks past PHP 7.4). Production packages are unchanged. `composer phpstan` passes again after #260 (pathfinder #278).
- pathfinder_esi (#6): `phpVersion: 80500`, deprecation rules, PHPStan 2.3, Rector 2.7, new baseline.
- WebSocket server (websocket #3): its own PHPStan 2.3 (level 8, `phpVersion: 80500`, deprecation rules) and Rector 2.7 setup. Dev dependencies only.

### For contributors

- **CI on pull requests and `master`** (containers #150, pathfinder #348, websocket #7, pathfinder_esi #10). pathfinder, pathfinder_websocket and pathfinder_esi check Composer files, PHP syntax, PHPStan against the baseline and `composer audit`. pathfinder also runs jshint. pathfinder-containers lints the workflows and compose files and builds both images.
- **Dependabot** (pathfinder #350, websocket #8, pathfinder_esi #12). pathfinder now gets grouped weekly updates and watches GitHub Actions. pathfinder_websocket and pathfinder_esi are now checked weekly too.

## v3.0.1

### PHP 8.5

- **PHP 8.3.36 → 8.5.12** (default `PHP_VERSION`). Done with real fixes, not by hiding deprecations (F3 turns them into 500s).
- **react/promise 2.11 → 3.3, react/socket 1.9 → 1.17, react/promise-stream 1.3 → 1.7, clue/ndjson-react 1.2 → 1.3.** Promise 2 has implicit nullables and a `case …;` that is a fatal error on 8.5. Promise 3 only rejects with `Throwable` and moved `FulfilledPromise`/`RejectedPromise` to an internal namespace, so `AbstractSocket::write()` now never rejects: errors resolve with a `['task' => 'error', 'load' => <message>]` payload. `NullSocket` does the same. `Api\Map::getAccessData` and the `/setup` socket check read that payload. A rejection nobody handled would otherwise be logged on every request when the socket is down.
- **Monolog 2.9.2 → 2.11.1.** 2.9.2 `Logger::addRecord()` has an implicit nullable: the first log write 500s on 8.4+.
- App: `fgetcsv()` passes `$escape`; `?float`/`?\Closure` on `AbstractCron::isExecutionTimeLeft()` and `FileHandler::readFileReverse()`; `(double)` → `(float)` in `SystemModel`.
- PHP 8.5 runtime deprecations (not visible to `php -l`): `\PDO::MYSQL_ATTR_*` → `\Pdo\Mysql::ATTR_*` on 8.4+ in `Config`; `SplObjectStorage::contains()/attach()` → `offsetExists()/offsetSet()` in `LogCollection`; `AbstractIterator` turns `\stdClass` ESI data into an array before `ArrayIterator`; dropped a no-op `curl_close()` in `AbstractWebhookHandler`; Dockerfile removes Cortex's `setAccessible()` calls.
- **pathfinder_esi `v3.0.1`** (pinned `3.0.*`): explicit nullables in `CacheEntry` and `PrivateCacheStrategy` (the 8.5 500 on `/` and `getEveServerStatus`), and `GuzzleLogMiddleware` logs a failed request with no response as `NULL 0` instead of a NOTICE that 500'd `/api/rest/SystemThera` and `SystemTurnur` (T67).
- **WebSocket server (`pathfinder_websocket`).** react/promise 2.11 → 3.3 (`RejectedPromise` → `Promise\reject()`, error handlers take `\Throwable`). `pf-websocket.Dockerfile` installs with `composer:2` and runs on `php:${PHP_VERSION}-cli-alpine` (8.5.12), so PHP no longer follows `composer:2`. guzzlehttp/psr7 2.9 → 2.13, symfony/http-foundation and symfony/routing 6.4.35/37 → 6.4.48/47 (8 advisories). `MapUpdate`: no warning when access data names a map with no subscribers.
- **Map groups marked beta.** The map settings checkbox reads "Enable Groups (beta)".
- **phpcs composer hooks removed.** `post-install-cmd`/`post-update-cmd` ran `vendor/bin/phpcs`, a dev dependency, so `composer install --no-dev` failed (exit 127) without `--no-scripts`. `composer phpcs` sets `installed_paths` itself.

### PHP runtime on the official PHP image (CVE-2026-109618, CVE-2026-109619)

- **PHP 8.3.15 → 8.3.36** (later 8.5.12, see above). Fixes two critical remote code execution bugs in PHP itself (out-of-memory handling and stale state between requests). The runtime used to come from `trafex/php-nginx:3.6.0`, whose Alpine 3.20 packages are stuck on 8.3.15, so a rebuild could not pick up fixes.
- The runtime stage now builds from `php:${PHP_VERSION}-fpm-alpine` with nginx and supervisord added. `PHP_VERSION` is a build argument, so other releases can be tested with `--build-arg`. composer runs on the same image.
- Extensions match the old image where Pathfinder uses them: gd, intl, pdo_mysql, redis, sodium, opcache, and igbinary. F3 serializes its Redis cache with igbinary when it is loaded, so without it an upgraded install cannot read its existing cache (`/setup` and cron fail with `unserialize()` errors). Dropped unused `event`, `sockets`, `msgpack` and `mysqli`.
- `php.ini`: `session.upload_progress.enabled = 0` (unused; the confirmed PHP-FPM route for CVE-2026-109619) and `expose_php = Off`.

### Wormhole data refreshed from ESI

- **J244 statics showed blank on the map.** CCP has two types named "Wormhole J244" (30667, 73748). The seed had no attributes for 73748, and `initData` keys wormholes by name, so the empty one won. Affects all 112 systems with a J244 static.
- **Wrong wormhole attributes in the seed.** 45 of 130 wormhole types in `export/sql/eve_universe.sql` differed from ESI: target class, lifetime, mass or signature strength. Some sets belonged to other wormholes (seed Z971 was lowsec, 24 h, 3.3B kg; ESI: C1, 16 h, 100M kg). ESI now wins for all of them, including the April manual edits (I078/L687/O546 lifetimes, J377/J492 signature strength, C729/F216 class codes).
- **New types R327 and O753** (97881, 97882) added.
- **`export/tools/refresh_universe_types.php`** (new): fetches from ESI everything the `/setup` import buttons cover (Ships category 6, Structures category 65, Wormholes group 988) and rewrites their `category`, `group` and `type` rows, all wormhole `type_attribute` rows and any missing `dogma_attribute` rows in the seed. Scan strength (1908) still comes from `export/csv/wormhole.csv`. Fetches 10 requests at a time (~45 s). Run it again when CCP changes ships or wormholes; usage is in the file header. `eve_universe.sql.zip` rebuilt.
- **Stale ships and structures in the seed.** 30 ship types differed from ESI: 13 masses (Marauders, Black Ops, Marshal, Python, Babaroga, Augoror Navy Issue; e.g. Paladin 160,000,000 → 128,000,000 kg), 9 capacities, 7 packaged volumes, a market group, 2 descriptions. 9 ships were missing (Dragoon/Algos/Corax Navy Issue, Talwar Fleet Issue, Salvation, Simurgh, Gaia, Ymir, Akoman) and group 5120 "Command Carrier". Ship mass feeds the jumped-mass log on connections.
- **`/setup` Wormholes import wrote attributes onto the wrong types.** `GroupModel::loadTypesData()` reuses one `TypeModel` (Cortex `rel()` returns a shared instance). `TypeModel::reset()` overrode Cortex's `reset()` without calling the parent, so the relation cache was never cleared and `$this->attributes` still held the previous refreshed type's rows. `syncDogmaAttributes()` then wrote the current type's ESI values onto them, and left the current type's own rows unchanged. `reset()` now calls `parent::reset()`.
- **`/setup` Wormholes, Ships and Structures imports always refetch from ESI.** They used to skip rows refreshed in the last 60 days (`isOutdated()`), so a rerun did not pick up CCP's changes, and a second run after a partial one changed nothing. `loadById()` takes a `forceRefresh` option (applies to that row only); `setupGroup()`, `setupCategory()`, `CategoryModel::loadGroupsData()` and `GroupModel::loadTypesData()` pass it, for the category and group rows too. Ships now imports 1 group per request (was 2): the largest group (85 types) takes about 35 s of the 120 s `/api/Setup/` timeout.
- Existing installs: run the `/setup` Wormholes import once to pull ESI's current data, or reimport `eve_universe` from the seed.

### Wormhole statics from Tripwire

- **`export/tools/build_system_static.php`** (new): rebuilds `export/csv/system_static.csv` and the seed's `system_static` rows from [Tripwire's `statics.json`](https://bitbucket.org/daimian/tripwire/src/production/tools/statics.json) (MIT). CCP publishes no statics (not in ESI or the SDE); Tripwire's list is maintained from player reports with a commit per change. Names and wormhole codes map to ids through the seed. Unchanged (system, wormhole) pairs keep their id; new pairs get new ids. Prints the statics added and removed. Sources are listed in `export/csv/README.md`.
- **Statics updated:** 34 added, 4 removed (3,772 → 3,802 in 2,605 systems). Turnur gets B449, N944, S199; the five drifter systems get N062, O477, R474, Y683, Z647; K346 for J011355, J011824, J012773, J010366; Y790 for J005663; J015092 J244 → N110; J011824 U210 removed; J011790 D792 removed; J000487 C008 removed. Our old list matched anoik.is exactly; Tripwire has these later corrections.
- **`/setup` statics import removes statics that are no longer in the CSV.** It only inserted/updated by id, so removed statics stayed forever. On the first request it now deletes rows whose id is not in the CSV, or whose id holds another (system, type) pair (`Api\Setup::deleteSystemStaticsNotInCSV()`).
- **`/setup` statics row counts the CSV** instead of a hard-coded 3772. The tooltip says to rebuild the systems index afterwards: statics are also cached in it.
- **`/setup` neighbour index target 5201 → 5202** (`app/requirements.ini`). The Zarzakh rows merged into the seed added one row, so the page showed 5202/5201.
- `export/tools/seed_sql.php` (new): SQL dump helpers shared by both tools. Reads data sections that mysqldump split into several INSERT statements (`planet`, `stargate`, `station`, `system`).

### Small fixes and version bump

- **Version 3.0.1.** `pathfinder/package.json`, `pathfinder/app/pathfinder.ini` and `static/pathfinder/pathfinder.ini`: `VERSION = v3.0.1`, so the asset build writes `public/{js,css,img}/v3.0.1/` and browsers load the new JS instead of cached v3.0.0 files. Run the asset build before building the image.
- **Every `/admin` action returned 404.** The image copies `static/pathfinder/routes.ini` over the app's `routes.ini`, and that copy still had `GET @admin` after the admin CSRF fix (A8-1) made the actions POST-only. Saving rights, kick, ban and map activate/deactivate/delete all 404'd. The copy now has `GET|POST @admin` and matches `pathfinder/app/routes.ini` again (T29).
- **`/setup` jump-table build 500 (A1-2, T14).** `Api/Setup.php`: `array_map([$universeDB, 'quotekey'], …)` instead of reading `quotekey` as a property.
- **`/setup` DB variable notice (A1-3).** `Controller/Setup.php`: no more `end(reset(…))` on a temporary.
- **Login 500 without a home clone location (A7-1).** `CharacterModel::updateCloneData()` guards the missing key; `pathfinder_esi` `Esi::getCharacterClonesRequest()` only maps `home_location` when ESI sends it (`pathfinder_esi` `v3.0.0-beta.2`).
- **`updateUserData` 500 for characters in a corp without faction or alliance.** `CorporationModel`/`AllianceModel::loadData()`: ESI omits `faction_id`/`alliance_id` when empty; they now default to `null`, which also clears a stale alliance when a corp leaves one. Seen 3 times in a week on goryn-server.
- **`updateUnloadData` 500 on tab close.** `navigator.sendBeacon()` sends no `X-Requested-With`, so F3 rendered `index.html` after the call and failed on `$tplPageTitle`. `Api\Map::updateUnloadData()` no longer renders a view, and skips the update without a character.
- **`updateUserData` 504s: PHP-FPM `pm = dynamic` (T7).** `static/php/fpm-pool.conf` used `pm = ondemand` with a 10 s idle timeout, shorter than the 12 s map poll, so most polls had to start a new worker. About one poll in 15 minutes per active client never reached PHP and nginx returned 504 after 40 s. `dynamic` keeps 2–6 idle workers ready (4 at boot, `max_children` still 50). On goryn-server: 0 × 504 in 12 h and 4,500 polls, against about one per active client every 15 minutes before. Cost: about 30 MB per idle worker.
- **`updateUserData` ESI calls are not retried (T7).** The client polls again a few seconds later, and retries (up to 2 × 5 s per call) pushed requests past nginx's 40 s limit. The slow-request timing log added for T7 in the betas (`logs/slow_request.log`) is removed again: it showed the 504s were not slow PHP. The fix for those is `pm = dynamic`, tested on goryn-server.
- **Map log 500 (`getLogData`).** `ReverseSplFileObject::setLineCount()` passed `null` to `SplFileObject::setFlags()`. PHP 8.1 deprecates that, F3 turns it into a 500, and the map log never loaded. It now passes `0`. Seen on every `getLogData` call on goryn-server.
- **System delete 500 (activity log).** `LogController::push()` incremented a counter that did not exist yet when the buffered row for the same character and map came from a different action, so a bulk `DELETE /api/rest/System/…` hit `Undefined array key "systemDelete"`. Missing counters now start at 0, and a buffered row at index 0 is found again (it was treated as "not found"). Seen once on goryn-server.
- **Quieter supervisord.** `static/supervisord.conf`: `loglevel=warn` drops the `reaped unknown pid` INFO line that every cron job logged (the `/cron` dispatcher starts each job as a detached process, so supervisord as PID 1 reaps it; about 2,000 lines a day). Unexpected program exits are still logged. `user=root` removes the start-up CRIT warning.
- **Killboard r2z2 proxy.** `Api\Killboard` now extends `AccessController` (logged-in characters only); r2z2 outbound timeout 15 s → 8 s. `static/nginx/site.conf`: `limit_req zone=api burst=120 nodelay` on `/api/Killboard/r2z2/`, which skipped the `/api/` limit.

### Low audit fixes and clean-ups (A6-3, A7-2, A7-3, A9-3)

- **EVE-Scout response guards (A7-3).** `AbstractEveScoutController` and `Rest/Route.php` skip Thera/Turnur entries with missing keys. Before, a change in EVE-Scout's format made every poll 500 and call EVE-Scout again.
- **GitHub release notes cached (A6-3).** `Api\GitHub::releases()` caches the formatted releases for an hour (5 min when GitHub returns none). Each uncached call made five GitHub API calls, and the server shares GitHub's 60 per hour unauthenticated limit. Markdown is rendered with the `goryn-clade/pathfinder` context, so `#123` links point at this repo, not exodus4d.
- **Bad JSON on a 2xx ESI response (A7-2).** `pathfinder_esi` `AbstractApi` decodes the body inside a guard and returns the usual error body, instead of a 500 in the calling page (`pathfinder_esi` `v3.0.0-beta.2`).
- **Webhook URL kept out of the log (A9-3).** A failed Slack/Discord POST logs only the host; the URL is the webhook's secret.
- **Login page warning text.** `Api\User::getCookieCharacter()` sets `message`, which `login.js` shows; "Character verification failed" had an empty detail line.
- **JS cookies.** `Util.setCookie()` adds `SameSite=Lax`, and `Secure` on HTTPS (`cookie` consent flag, `old_char_id`). Needs an asset rebuild.
- **SSO catches.** `Ccp\Sso` catches `\Throwable` around token expiry and JWT verification, so a `TypeError` is handled like other failures.
- **nginx.** Comments on the two Gixy-Next false positives (unanchored dotfile deny, `proxy_buffering off` on the WebSocket location), so re-runs don't raise them again.

- **`pathfinder_esi` pinned to `3.0.0-beta.2`** (`composer.json`, `composer.lock`). Brings A7-1 and A7-2 into the image.

### Hardening follow-ups (PKG 1, 2, 4)

- **`MYSQL_PASSWORD` boot guard.** `static/entrypoint.sh` exits FATAL when it is empty; `pf-db` would not start, and `pf` only showed DB connection errors. Empty `REDIS_PASSWORD` stays allowed (means no auth).
- **ESI log: non-JSON error bodies.** `pathfinder_esi` `GuzzleLogMiddleware` strips tags, collapses whitespace and caps the logged text at 200 chars (proxy HTML error pages); the JSON branch no longer reads `->error` on a non-object. Ships in `pathfinder_esi` `v3.0.1-beta.1`.
- **Session id on login.** `Api\User::loginByCharacter()` regenerates the session id before the `SESSION.*` writes, not after, so the order no longer relies on PHP-FPM's shutdown sequence.
- **Remember-me comment.** `Controller::getCookieCharacters()` documents why a validator mismatch keeps the row (theft-signal trade-off).

### Dependency security updates (Dependabot)

- **`composer.lock`:** Guzzle 7.10.0 → 7.15.5, psr7 2.9.0 → 2.13.1 (plus promises, deprecation-contracts, polyfill-php80), php_codesniffer 3.13.5 → 3.13.6 (dev). The image already shipped these Guzzle/psr7 versions, because `pathfinder.Dockerfile` runs `composer update`; the lock now matches. `composer audit` is clean.
- **npm (build only):** `gulp-bytediff` (unmaintained; pulled in `lodash.template` and `gulp-util`) replaced by a small `bytediff` helper in `gulpfile.js`. Lock file updated within existing ranges (postcss 8, js-yaml, immutable, brace-expansion, nanoid, browserslist, …); `overrides` lift lodash to 4.18 and jshint's minimatch to 3.1. A clean `./build-assets.sh` produces byte-identical `public/*/v3.0.1`.
- Remaining Dependabot alerts are all in the gulp toolchain (imagemin, gulp-sourcemaps, gulp 4) and need plugin replacements; deferred.

### Reproducible PHP dependencies

- **`pathfinder.Dockerfile` runs `composer install`, not `composer update`.** Each build now installs exactly what `composer.lock` lists, so the image ships the tested versions. Before, every build resolved fresh versions: beta.3 shipped fatfree-core 3.9.3 and php-jwt 7.2.1 while the lock said 3.9.2 and 7.0.5. To update a PHP dependency, update `composer.lock` in the pathfinder repo.
- **`composer.lock`:** fatfree-core 3.9.3, php-jwt 7.2.1, matching what beta.3 shipped.
- **Vendor patches fail loudly.** The three fatfree-core `sed` patches ended in `|| true`, and the f3-cortex patch had no check, so a dependency update that moved a patched line skipped the patch without an error. Each patch now greps for its line first, and the build stops if it is missing.

### Sharing and deployment hardening

- **Corp/alliance sharing flags need a right.** `Api\User::saveAccount()`: changing your corporation's "shared" flag (whether other corps may share maps with it) needs the corp's `map_share` right, the same right as sharing corp maps (default `MEMBER`, so nothing changes until a corp restricts it on `/admin`). The alliance flag needs the `CORPORATION` or `SUPER` role. Before, any member could change both for everyone. A refused change shows an error in the account dialog.
- **Only the map owner changes sharing or type.** New `MapModel::isOwnedBy()`: the owner is the map's creator (private map) or the creator's current corporation/alliance. On a shared map, a guest corp/alliance/character can still edit map settings with `map_update`, but its sharing changes are ignored and a type change is refused, so it can no longer remove the owner's access. If the creator is gone or the owner has lost access, everyone with access counts as owner (the old behaviour), so no map is locked.
- **Redis password off the command line.** `compose.yml` (and `compose.dev.yml`): `pf-redis` no longer passes `--requirepass` as an argument, where any user on the host could read it with `ps`. The password goes from the environment into a private `/tmp/requirepass.conf` that Valkey includes. An empty `REDIS_PASSWORD` still means no auth. The entrypoint removes an old `/tmp/requirepass.conf` first: on a restart of the same container the file (owned by `valkey`) is still there, and `fs.protected_regular=2` (Ubuntu default) stops root from rewriting it, so Valkey looped with `Permission denied` (took map.goryn.wtf down on 10 Oct 2026).
- **nginx re-resolves `pf-socket`.** `site.conf`: `/ws/map/update` proxies to a variable with `resolver 127.0.0.11 valid=10s`, instead of the `upstream websocket` block that resolved once at start. A restart of `pf-socket` alone (new IP) no longer breaks live map updates until `pf` restarts. `entrypoint.sh` now substitutes `PATHFINDER_SOCKET_HOST` in `site.conf`.
- **nginx `worker_rlimit_nofile` 20000 → 40000.** Each proxied WebSocket uses two file descriptors, so a worker could run out before reaching `worker_connections 19000`.

### `/setup` "Wormholes" import 500 (duplicate `type_attribute`)

- `Universe/TypeModel::syncDogmaAttributes()` added new attribute rows through `$this->rel('attributes')`. Cortex's `rel()` returns one shared (`\Registry`) instance per relation that is never reset, so after the first insert every later "new" attribute was an UPDATE of the last saved row: it moved that row to another type/attribute, and failed with `Duplicate entry '<typeId>-<attributeId>'` when that pair already existed. Now each new row is a fresh `TypeAttributeModel` (and `DogmaAttributeModel`), and an existing `(typeId, attributeId)` row is loaded and updated instead of inserted twice.
- Earlier imports may have moved attribute rows between types. Running the Wormholes (and Structures) import again re-syncs each type's attributes.
- Same shared-`rel()` insert bug fixed in three more places, now using `getNew()`:
  - `Universe/SystemModel::updateSovereigntyData()` / `updateFactionWarData()`. The `updateSovereigntyData` cron loops over every system in one process, so each new sovereignty / faction-war row moved the previous system's new row (both tables are unique on `systemId`); only the last new system of a run kept its data.
  - `Pathfinder/CharacterModel::updateLog()` (new location log) and `getLogPrevSystem()`. Low risk today (one character per request), but a second new log in the same process would have taken over the first character's log row.

### Access-check fixes (audit A2-1, A2-2, A2-3, A2-4, A3-1)

From `.claude/AUDIT-2026-09-code-audits.md`. All inherited from exodus4d.

- **Connection move across maps (A2-1).** `Rest/Connection.php` `put()`: an existing connection is now loaded through `$map->getConnectionById()`, so only a connection on the caller's map can be changed. Before, any connection ID could be moved onto the caller's map.
- **Log leak (A2-2).** `Rest/Log.php` `update()` returns `false` when `hasAccess()` fails. `PATCH`/`DELETE` no longer send back another map's connection, signatures and jump logs.
- **Structure access (A2-3).** `StructureModel::hasAccess()` now checks that the structure is linked to the caller's corporation. The old Cortex `has()` call never applied, so any character with a corp could edit or delete any structure.
- **Map rights enforced on the server (A2-4).** New `CharacterModel::hasMapRight()` applies the same rules as the JS (`Util.hasRight()`): `SUPER` always, `MEMBER` right means everyone, otherwise the role must match. Private maps: always. Alliance maps: everything except delete (`SUPER` only).
  - `Rest/Map.php`: `PUT` needs `map_create`, `PATCH` needs `map_update` (settings) or `map_share` (sharing only), and a map type change also needs `map_delete` on the old type. `DELETE` uses the same helper; it used to refuse a `CORPORATION`-role admin when the right was `MEMBER`, and refuse `SUPER` unless the role matched exactly.
  - `Api/Map.php` `import()` needs `map_import`.
  - `MapModel::setData()` takes only the fields the settings dialog edits (`MapModel::EDITABLE_FIELDS`). `active` is no longer settable through `PATCH`; deactivating needs `DELETE`.
  - Saving map settings without share fields (the edit tab, or a member without `map_share`) no longer resets the map's sharing to the owner only.
- **Corp rights moved to another corp (A3-1).** `CorporationRightModel::setData()` only sets `roleId`.

### Stored XSS fixes (audit A5-1 to A5-6, A5-8, A5-9)

Needs an asset rebuild (`build-assets.sh`).

- **System description (A5-1).** New vendored `js/lib/purify.min.js` (DOMPurify 3.4.16, RequireJS path `purify`) and `Util.sanitizeHtml()`. The system info panel (`system_info.js`) and the add-system dialog (`map/system.js`) sanitise the Summernote HTML before rendering. Formatting, lists and links still work; scripts and event handlers are removed.
- **Signature description (A5-2).** `system_signature.js`: the description column escapes on display.
- **Structure name and note (A5-3).** `system_intel.js`: both columns escape on display, and so does the note popover.
- **Jump log names (A5-4).** `connection_info.js`: the ship and character `<img>` tags are built with jQuery, so `title` values are escaped (`Util.htmlEncode()` does not escape quotes).
- **System alias (A5-5).** Escaped in the map info systems table (`map_info.js`) and the structure paste confirm (`system_intel.js`).
- **Debug overlay (A5-6).** `overlay.js`: connection and endpoint scope/type escaped.
- **Map icon (A5-8).** `MapModel::set_icon()` accepts only `fa-[a-z0-9-]` and falls back to `fa-desktop` (covers settings and import). `module_map.js` skips an invalid stored icon instead of throwing.
- **Rally email (A5-9).** `MailFormatter`: the greeting (holds the map name) and the user's rally message are HTML-escaped before the template prints them with `| raw`.

### Medium audit fixes (A6-1, A8-3, A3-2, A8-1)

- **Discord/Slack mention injection (A6-1).** Discord payloads (`DiscordMapWebhookHandler`, `DiscordRallyWebhookHandler`) set `allowed_mentions: {parse: []}`, so a map name like `@everyone` no longer pings. Slack: `AbstractWebhookHandler::escapeSlackText()` escapes `&`, `<`, `>` in text fields, so `<!channel>` is shown, not run.
- **Setup actions reach outside the app (A8-3).** `Setup.php`: `clearFiles` takes a key (`TEMP`/`CACHE`, from `getClearableDirs()`) instead of a path. `flushRedisDb` only connects to Redis hosts from the app's own config (`getRedisHosts()`: `CACHE`, `API_CACHE`, session handler), so the Redis password is never sent to another host.
- **Webhook URLs sent to every map client (A3-2).** `MapModel::getData()` no longer contains `slackWebHookURL`, `discordWebHookURLRally`, `discordWebHookURLHistory` (it still has the enabled flags). New `GET /api/rest/Map/<id>` returns them (`MapModel::getWebhookData()`), 401 without `map_update`. `map_settings.js` loads them when the dialog opens; if that request fails, the dialog does not open (saving with empty fields would clear the webhooks).
- **Admin CSRF (A8-1).** `/admin` actions (rights save, kick, ban, map activate/deactivate/delete) need `POST` with a per-session token (`Admin::getAdminToken()` / `isValidAdminPost()`); a GET to an action URL just redirects to the page. `routes.ini`: `GET|POST @admin`. Templates: the settings form posts the token; action links carry `data-method="post"` and `admin.js` submits them as a form. Ban now redirects after the action like the others.

## v3.0

### `PF_SESSION_SHARING` env var

- `static/pathfinder/pathfinder.ini`: `[PATHFINDER] SESSION_SHARING` now reads `$PF_SESSION_SHARING`, so operators set it in `.env` instead of editing the ini. `static/entrypoint.sh` defaults it to `0` (unchanged behaviour). Documented in `.env.example`, `README.md` and `MIGRATION-v2-to-v3.md`.

### Setup auth bypass and nginx hardening (release gate 13, beta.4)

Audit findings A8-2, A10-2, A10-1 and A9-1 (`.claude/AUDIT-2026-09-code-audits.md`).

- **Setup page reachable without Basic Auth (A8-2).** nginx only protected `location = /setup`, but F3 matched routes case-insensitively, so `/SETUP`, `/Setup` and `/setup%2F` reached the setup page with no login — and the page contained `APP_PASSWORD`. Now:
  - `static/nginx/site.conf`: `location ~* ^/setup(/|$)` covers every spelling, and sets `fastcgi_param PF_SETUP_AUTH 1`.
  - `pathfinder/app/Controller/Setup.php`: `beforeroute()` returns 404 unless `PF_SETUP_AUTH` is set, i.e. the request came through the Basic Auth location.
  - `Setup.php`, `Api/Setup.php`: setup actions use a random per-session token (`getSetupToken()` / `isValidSetupToken()`) instead of `APP_PASSWORD`. `APP_PASSWORD` is now only the Basic Auth password and never appears in a page, URL or log. `/api/Setup/*` only works from a browser session that loaded `/setup`, so it also stops working when setup is disabled.
- **Case-sensitive routes (A10-2).** `static/pathfinder/config.ini`, `pathfinder/app/config.ini`: `CASELESS = FALSE`. `/Api/…` and `/API/…` used to reach the API while skipping the `^~ /api/` rate limit; they now 404. `site.conf` also rate-limits `~* ^/api/` as a second layer.
- **Real client IP for rate limiting (A10-1).** `static/nginx/nginx.conf`: `set_real_ip_from` the private ranges + `real_ip_header X-Forwarded-For` + `real_ip_recursive on`. Behind Traefik every request used to come from Traefik's IP, so all users shared one 30 r/s bucket. Access logs and the WebSocket `X-Forwarded-For` now show the real client.
- **Only `index.php` runs (A9-1).** `site.conf`: `location = /index.php` replaces `location ~ \.php$`; any other `.php` returns 404 (vendor test scripts, compiled templates and app classes used to run when requested directly). `/app/`, `/vendor/`, `/tmp/`, `/logs/`, `/history/`, `/export/`, `composer.*`, `package*.json` and `gulpfile.js` return 404.
- **Build unblocked: removed `cache/filesystem-adapter`.** Composer now refuses every `league/flysystem` 1.x (advisories `PKSA-w9tt-7782-78jx` / CVE-2026-102601, published 2026-09-29, and `PKSA-pwh8-d4fr-nywn`), so every image build failed at `composer update`. The adapter was only the ESI cache fallback for when Redis is down (dead in the Docker stack, where sessions need Redis too). `pathfinder/composer.json` + `composer.lock` (`composer remove`: adapter, flysystem, mime-type-detection); `pathfinder/app/Lib/Api/AbstractClient.php` now falls back from Redis straight to the in-memory array pool.

### MIGRATION doc: rewrite steps 1–6 after the v2 → v3 dress rehearsal (release gate 8)

- `MIGRATION-v2-to-v3.md`: rehearsed on a copy of live data (2026-09-29); the old steps failed as written. Now:
  - Step 1 shuts the v2 database down cleanly (`mysqladmin shutdown`). `docker compose down` kills it, and MariaDB 10.11 then refuses the volume ("Upgrade after a crash is not supported").
  - Step 4 upgrades the volume in place with `mariadb-upgrade`. The `--all-databases` dump is rollback-only: restoring it into 10.11 fails on `mysql.proc`.
  - `eve_universe` is streamed from the host; `mariadb:10.11` has no `unzip`.
  - Branch is `release/v3.0`; removed claims about `_docker-compose.yml` and `compose.test.yml`.
  - Step 3 lists values to carry over (`MYSQL_PF_DB_NAME`, `COMPOSE_PROJECT_NAME`, …), sets `PF_SETUP_ENABLED=1` for `/setup`, and warns that a blank allowlist opens login to everyone.
  - Step 5 lists the current startup FATAL messages. `migrate-tokens.php` no longer needs `-e TOKEN_ENCRYPTION_KEY`. Redis snapshot uses the real volume name.
  - Rollback uses a fresh volume, since v2 can't open a 10.11-upgraded one.
- `README.md`: `eve_universe` import streams the `.sql` file instead of needing `unzip` on the host.

### TokenCipher: fail closed instead of 500 on a bad key (release gate 2)

- `pathfinder/app/Model/Pathfinder/CharacterModel.php`: `getAccessToken()` catches the `RuntimeException` that `TokenCipher::decrypt()` throws for a missing/malformed `TOKEN_ENCRYPTION_KEY` and returns `false`, so the character re-authenticates instead of every request returning HTTP 500. Defense in depth — the entrypoint guard already refuses to boot with a bad key.

### Startup guards: required secrets and legacy allowlist vars (release gate 1 + 3)

- `static/entrypoint.sh`: `pf` now exits FATAL at boot when:
  - `WS_TOKEN_SECRET` is absent, non-hex or shorter than 32 chars (same rule `pf-socket` already enforces)
  - `CCP_SSO_SECRET_KEY` is empty (previously surfaced only as `invalid_client` at first login)
  - `APP_PASSWORD` is empty (previously `htpasswd` created an empty-password `/setup` login)
  - any `PF_LOGIN_WHITELIST_*` is set while its `PF_LOGIN_ALLOWLIST_*` is blank — a carried-forward v2 `.env` would otherwise silently open login to every EVE character
- `pathfinder/app/Controller/Api/Map.php`: `getAccessData()` throws instead of signing WS tokens with an empty/short `WS_TOKEN_SECRET` (defense in depth behind the boot guard)
- `.env.example`, `MIGRATION-v2-to-v3.md`: document the new refuse-to-start behaviour

### Signature module: fix missing "Wandering" optgroup in type dropdown

- `pathfinder/js/app/ui/module/system_signature.js`: in `getSignatureTypeOptions()` the gate that pushes the "Wandering" `<optgroup>` was keyed on `newSelectOptionsCount > 0`, but that counter is only incremented in the fallback branch of the ternary used to compute each option's `value` — i.e. only when `Init.wormholes[whName].typeId` is missing. Now that every wandering wormhole has a real `typeId` in `Init.wormholes`, the counter stayed at 0 and the entire Wandering optgroup was silently dropped from the dropdown (affected all w-space classes — observed as e.g. T405 not selectable from a C3). Switched the gate to `fixSelectOptions.length > 0`.

### MIGRATION doc: break-fix entry for stale Valkey serialization 500s

- `MIGRATION-v2-to-v3.md`: new "Break-fix scenarios" section documenting the symptom — every page 500s with `GuzzleHttp\Psr7\Uri::$composedComponents` dynamic-property `E_DEPRECATED` notices spamming the PHP-FPM log — and its fix: `valkey-cli FLUSHALL`. Cause is PHP 8.2 raising deprecations on `unserialize()` rehydrating cached objects whose vendor property shape shifted between rebuilds (Dockerfile runs `composer update` against constraint ranges, so patch versions drift). FAQ "Do I need to clear caches?" updated to cross-link.

### Signature module: "+ create unknown system" shortcut in Leads-to popover

- `pathfinder/js/app/ui/module/system_signature.js`: small `+` icon added to the right of the "Leads to" popover-title for wormhole signatures. Clicking it opens the Add-System dialog with the **Unknown** toggle pre-checked, the **Security Class** dropdown pre-filled from the signature's wormhole type via `Init.wormholes[].security` (E545 → 0.0, N968 → C3, …; blank for generic K162/unset/ambiguous), and the source-system pre-bound so a connection is drawn automatically. On successful creation the new connection is auto-linked back into the originating signature row via `PATCH /api/rest/Signature/{id}` — no manual round-trip.
- New helpers on `SystemSignatureModule`: `securityClassForTypeId()`, `triggerCreateUnknownSystem()`, `linkSignatureToConnection()`, `renderConnectionCell()`. Added `app/map/system` to the module's `define()` imports.
- `pathfinder/js/app/map/system.js`: `showNewSystemDialog(options)` now respects optional `options.unknownSystem` (bool) and `options.securityClass` (string) prefill flags; ignored when the map disables `allowUnknownSystems`. The system-search Select2 init is now lazy — when the dialog opens already in Unknown mode the init is skipped, suppressing the auto-opening Select2 dropdown that previously appeared overlaying the modal; the init runs on demand if the user later toggles Unknown off.
- `linkSignatureToConnection()` now renders the "Leads to" cell directly via `FormElement.formatSignatureConnectionSelectionData` after `tableApi.draw()`. Previously the auto-link path left the cell showing the raw `connection.id` integer until the next full page reload, because xEditable's `display()` callback was never invoked (we never went through its submit flow) and its cached source list didn't contain the freshly-created connection. The new `renderConnectionCell()` helper mirrors the column's existing display logic using a fresh call to `getSignatureConnectionOptions`; the editable's internal value is also nudged via `option('value', …)` so the next popover open highlights the right system.

### Rename: whitelist → allowlist (breaking)

- **Breaking** for operators: `PF_LOGIN_WHITELIST_CHAR` / `PF_LOGIN_WHITELIST_CORP` / `PF_LOGIN_WHITELIST_ALLIANCE` env vars renamed to `PF_LOGIN_ALLOWLIST_*`. Update `.env` accordingly — no compat shim
- `pathfinder/app/Enum/ConnectionType.php`: `whitelist()` → `allowlist()`
- `pathfinder/app/Model/Pathfinder/ConnectionModel.php`: `getConnectionTypeWhitelist()` → `getConnectionTypeAllowlist()`
- `pathfinder/app/Controller/Api/Rest/Route.php`: caller updates + comments
- `pathfinder/app/Controller/Ccp/Universe.php`: internal var/param renames (`$regionsWhitelist`, `$constellationsWhitelist`, `$categoriesWhitelist`, `$groupsWhitelist` → `*Allowlist`)
- `pathfinder/app/Data/Mapper/AbstractIterator.php`: `$keyWhitelist` → `$keyAllowlist`
- `pathfinder/app/Model/Pathfinder/CharacterModel.php`: auth error strings + local vars renamed (`$whitelistCharacter`/`$whitelistCorporations`/`$whitelistAlliance` → `$allowlist*`); F3 config keys (`login.character`/`corporation`/`alliance`) unchanged
- `websocket/app/Component/MapUpdate.php`: 3 comment updates
- `.env.example`, `static/pathfinder/pathfinder.ini`, `README.md`: env-var name + doc updates

### Docker build: composer `--no-scripts` (exit 127 fix)

- `pathfinder.Dockerfile`: add `--no-scripts` to the `composer update --no-dev` invocation; upstream `pathfinder/composer.json` declares `post-install-cmd`/`post-update-cmd` hooks calling `vendor/bin/phpcs` (a `require-dev` binary that doesn't exist under `--no-dev`), which caused clean `--no-cache` rebuilds to fail with exit 127
- Split the vendor-patch chain into one `RUN` per patch so inline comments can't break a `&&` chain; cherry-picked from samoneilll/pathfinder-containers@dfd1b64b

### Deployment & dependency hygiene audit (PKG 5 audit)

- Full audit of `.env.example` documentation, operator rotation playbook, Composer/npm CVE surfaces, libsodium runtime assertion, `.dockerignore` coverage, compose port exposure, and container user
- Composer CVE scan: CLEAN (zero advisories for both `pathfinder` and `websocket`); npm: N/A (no runtime deps)
- Findings doc: `.claude/AUDIT-PKG-5-deployment-and-dependency-hygiene-findings.md`
- `.dockerignore` (new): exclude `.env`, `letsencrypt/`, `.git/`, `.claude/`, `pathfinder/node_modules/`, `pathfinder/vendor/`, `websocket/vendor/`, `logs/`, `stubs/` from build context; prevents live secrets being transferred to the Docker daemon on every build
- `pathfinder/composer.json`: declare `ext-sodium: *` in `require` block; ensures `composer install` fails-fast if sodium extension is absent rather than discovering it at runtime
- `.env.example`: add `openssl rand -hex 32/16` generation hints for `MYSQL_PASSWORD`, `REDIS_PASSWORD`, `APP_PASSWORD`; add fail-behavior and rotation note for `CCP_SSO_SECRET_KEY`
- `.claude/MIGRATION-v2-to-v3.md`: add `WS_TOKEN_SECRET` and `CCP_SSO_SECRET_KEY` rotation procedures (both secrets previously lacked operator-facing "what do I do if this leaked?" guidance)

### Session, cookie & CSRF audit (PKG 4 audit)

- Full audit of PHP session cookie attributes, remember-me cookie hardening, CSRF posture, logout flow, SSO state validation, session regeneration, and concurrent-session policy
- No HIGH findings; 2 MEDIUM findings fixed
- Findings doc: `.claude/AUDIT-PKG-4-session-cookie-csrf-findings.md`
- `pathfinder/app/Model/Pathfinder/CharacterModel.php`: on full logout (last character signed out), replace two SESSION sub-key clears with `f3->clear('SESSION')` — calls `session_unset()+session_destroy()` and expires the PHPSESSID cookie; previously the session record persisted in the sessions table after logout
- `pathfinder/app/Controller/Controller.php`: when `deleteCookie=true`, expire the `char_*` remember-me browser cookie immediately after erasing the DB row; previously the cookie lingered in the browser until its 30-day TTL despite the DB row being gone

### WS auth & realtime scoping audit (PKG 3 audit)

- Full audit of HMAC validation, cross-character authorization, realtime data scoping, token lifecycle, origin allow-list, TCP bind, and connection/frame caps across all 8 investigation tasks
- All tasks passed; no security defects found
- Realtime authorization contract written: `.claude/AUDIT-PKG-3-realtime-authz-contract.md`
- `websocket/cmd.php`: added comment clarifying Docker compose must override `tcpHost` to `0.0.0.0` for inter-container PHP→WS communication

### Token leakage surfaces audit (PKG 2 audit)

- Full audit of all ESI token read sites, logging paths, browser-facing surfaces, caches, sessions, WS server logs, and F3 debug output at DEBUG=3
- Zero leaks found across all 7 investigation tasks
- Token-flow contract written: `.claude/AUDIT-PKG-2-token-flow-contract.md`
- No code changes required

### Token-at-rest fail-fast (PKG 1 audit)

- `entrypoint.sh`: validate `TOKEN_ENCRYPTION_KEY` is present and exactly 64 hex chars before launching supervisord; container exits non-zero with a clear `FATAL:` message on misconfig instead of booting and silently breaking SSO at first user login

### WebSocket security hardening

- `LogFileHandler`: restrict stream paths to `/var/www/html/pathfinder/history/map`; reject `..` traversal and out-of-root absolutes; drop world-writable `@chmod`
- `cmd.php`: fail-fast at boot if `WS_TOKEN_SECRET` is absent or shorter than 32 hex chars
- `WebSockets.php`: wrap `WsServer` in Ratchet `OriginCheck` using `WS_ALLOWED_ORIGINS` env var; production boot fails if empty; non-prod auto-allows localhost/127.0.0.1
- `Payload::jsonSerialize()`: emit only `task` and `load`; suppress `characterIds` server-routing field from outbound WS frames
- `AbstractMessageComponent`: reject new connections once 5000 are active; reject inbound frames over 64 KB before `json_decode`
- `composer.json`: bump `cboden/ratchet` →0.4.4, `react/*` to latest 1.x, `clue/ndjson-react` →1.3, pin `react/promise: ^2.11`; `rfc6455` v0.3.1 unblocked `guzzlehttp/psr7` →2.x and `symfony/*` →6.4.x; replace removed `Promise\Timer\TimeoutException` with `\RuntimeException` in `TcpSocket`; bump Dockerfile base to `composer:2`

### Return type completion + param types (Phase 2.X + 2.3)

- Eliminated remaining 126 `missingType.return` entries: `void`/`never` for event hooks and exception throwers; `: mixed` for Cortex virtual field getters (`SystemModel::get_*`); fixed `Api/Map::import()/getAccessData()` early `return $value;` bail-outs → `return;`
- Eliminated 77 `missingType.parameter` entries: `array` for F3 route handler `$params`, model `$data`/`$options`; `mixed` for Cortex virtual setters and `set_position()`; `Cron::__get()` typed `mixed` (contravariance with parent)
- **Result:** `missingType.return` 0, `missingType.parameter` 0; baseline 1,264 → 876 unique entries (−388)

### Iterable value type annotations (Phase 2.4)

- Ran Rector `TypeDeclarationDocblocksLevel` rules across all PHP source to auto-infer `array<K,V>` PHPDoc annotations; 7 Rector-inferred types were too narrow and corrected to `array<string, mixed>`
- Python bulk-annotation script applied `@param array<string, mixed>` / `@return array<string, mixed>` / `@var array<string, mixed>` across 131 files (449 total annotations)
- Fixed script double-counting bug that placed 2 annotations outside docblocks (`AbstractWebhookHandler.php`, `MapUpdate.php`)
- Fixed 13 `#[\Override]` placement errors (script inserted new docblock between attribute and function; merged into the pre-attribute docblock): `AbstractChannelLog`, `AbstractCharacterLog`, `AbstractMapTrackingModel`, `AbstractMapWebhookHandler`, `AbstractRallyWebhookHandler`, `LogCollection`, `MapLog`, `MapModel::getLogData`, `RallyLog`, `Setup::beforeroute`, `SocketHandler::handle`, `SystemModel::beforeUpdateEvent`, `SystemSignatureModel::beforeUpdateEvent`
- Fixed class-level `@method`/`@property` tags: `CcpClient`, `EveScoutClient`, `GitHubClient` (`sendBatch $configs`), `Cron` (`$jobs`)
- Fixed `Traversable` return types in `Search` (`getFilesByCallback/MTime/Size` → `Traversable<mixed, \SplFileInfo>`) and `SortingIterator::__construct` (`$iterator`)
- Fixed remaining edge cases: `CharacterModel::AUTHORIZATION_STATUS` constant, `Controller::getEnvironmentData` union return, `Config::setAllEnvironmentData` (dropped spurious `|mixed`), `MapModel::getSystems/getConnections` (`array<array-key, mixed>|CortexCollection`), `AbstractModel::indexExists`, `Sql::exec`, `Payload::$characterIds`, `MapUpdate::receiveData`
- **Result:** `missingType.iterableValue` 516 → 0; baseline 1,301 → 1,264 (−37)

### Return types + PHP 8.3 modernisation (Phase 2.1–2.2)

- `AbstractLog.$f3`: changed `null|\Base` → `\Base` (constructor always calls setF3())
- `LogCollection.$collection`: changed `null|\SplObjectStorage` → `\SplObjectStorage` (constructor always initializes)
- `AbstractModel.getFormattedColumn()`: added `: ?string` return type; fixed `strtotime()|false` → `int|null` for `date()`
- Rector PHP 8.3 set applied across 99 files: `#[\Override]` on all overrides, typed class constants, anonymous catch blocks, `(string)` casts where needed
- Rector TypeDeclaration rules applied: `void` return types on no-return methods, `bool`/`int`/`array` returns from strict return expressions, `?T` nullable return types, parent-based return type declarations
- `ConnectionModel/CorporationMapModel/MapGroupModel::clearCacheData()`: added `: void`
- **Result:** missingType.return 313 → 126 (−187); method.nonObject 39 → 29 (−10); total baseline 1584 → 1624 (+40 newly exposed by return type additions)

### Connection type enums (Phase 1b)

- `pathfinder/app/Enum/ConnectionType.php`: new PHP 8.1 backed string enum — 15 cases covering all valid `scope`/`type` column values; utility methods `whitelist()`, `eolCases()`, `jumpMassCases()`, `eolBaseSeconds()`; legacy `wh_eol` deliberately absent (callers map it to `WhEol1`)
- `ConnectionModel`: removed `$connectionTypeWhitelist` static array; `getConnectionTypeWhitelist()` delegates to `ConnectionType::whitelist()`; all scope/type string literals replaced with enum values; `set_type()` validates via `ConnectionType::tryFrom()`
- `Route.php`: EOL key→type map and scope/type filter literals → enum values
- `AbstractEveScoutController.php`: EveScout EOL phase mapping, jump-mass mapping, and `scope` literal → enum values
- `MapUpdate.php`: `$phaseBase` array replaced with `ConnectionType::eolCases()` + `eolBaseSeconds()`; `scope` SQL param literal → enum value
- **Result:** baseline 1,597 → 1,596 unique entries (stale property entry removed)

### F3 framework stubs (Phase 1a)

- `stubs/f3/`: hand-written PHPStan stubs for `\Prefab`, `\Base`, `\Template`, `\Log`, `\Audit`, `\Cache`, `\DB\SQL`, `\DB\SQL\Schema`, `\DB\Cortex`, `\DB\CortexCollection`
- `\Base` stub: `@method` declarations for all app-registered hive callables (ccpClient, ssoClient, gitHubClient, eveScoutClient, webSocket, getTimeZone, getDateTime); `@property` for $DB and $CACHE; concrete method signatures with typed array params
- `\DB\Cortex` stub: `__get/__set/__isset/__unset` magic (ActiveRecord pattern); `find()` returns `CortexCollection|false` (not the PHPStan-inferred intersection type); intentionally preserves 2 real `string-given-not-array` bugs in filter params
- `\DB\CortexCollection` stub: extends `\ArrayIterator<int, \DB\Cortex>` — eliminates `(CortexCollection&iterable<Model>)|false` intersection errors
- `\DB\SQL\Schema` stub: all `DT_*`/`DF_*` constants + `TableBuilder`/`TableModifier`/`Column` class hierarchy
- `phpstan.neon`: F3 vendor moved from `scanFiles` to `stubFiles`; Ratchet and Monolog remain in `scanFiles`
- **Result:** baseline 1949 → 1822 absorbed errors, 1651 → 1597 unique entries (−127/−54)

### Static analysis tooling restored (Phase 0)

- `phpstan.neon` / `phpstan-baseline.neon`: PHPStan level 8, 1949-error baseline; `scanFiles` covers F3 core, Cortex, Ratchet, Monolog vendor
- `.phpcs.xml`: PHPCompatibility ruleset targeting PHP 8.3+; excludes two pre-existing soft-reserved-keyword warnings (scope to fix separately)
- `rector.php`: Rector configured for PHP 8.3 across `pathfinder/app` + `websocket/app`
- `phpstan-bootstrap.php`: deprecation-suppressing bootstrap kept for reference
- `pathfinder/composer.json`: added `require-dev` — phpstan, phpcs, phpcompatibility, rector; added `scripts` for `phpstan`, `phpstan-baseline`, `phpcs`, `rector`; `post-install-cmd` registers PHPCompatibility standard
- `.github/workflows/static-analysis.yml`: CI runs PHPStan + PHPCS on every PR; fails on any new error not in baseline

- `Setup.php` / `environment.ini`: gated `/setup` controller behind new `ENVIRONMENT.SETUP_ENABLED` flag (default `1` in DEVELOP, `0` in PRODUCTION). Returns 404 when disabled. Lets prod images keep the route file intact while still locking out the wizard post-bootstrap.

---

### Security hardening

A full security review was performed across the container stack, covering CVE scanning, static analysis, PHP session config, nginx headers, and application auth flow. All findings are tracked in `findings.md`.

#### pathfinder-containers

**Container image / OS packages**
- `pathfinder.Dockerfile`: Added `apk upgrade --no-cache` to runtime stage; bumped build stage to `php:8.3-fpm-alpine` — resolves CVE-2024-11236 (PHP RCE, Critical) and ~135 further Critical/High CVEs in libcrypto3, libexpat, libxml2, aom-libs, sqlite-libs

**nginx hardening**
- `static/nginx/nginx.conf`: `server_tokens off` — suppresses nginx version in error responses; added `limit_req_zone $binary_remote_addr zone=api:10m rate=30r/s` for API rate limiting
- `static/nginx/site.conf`: Added `/api/` location with `limit_req zone=api burst=60 nodelay`; added security headers: `Strict-Transport-Security`, `Referrer-Policy`, `Permissions-Policy`; `fastcgi_hide_header X-Powered-By` — suppresses Fat-Free Framework version disclosure

**PHP session cookie flags**
- `static/php/php.ini`: `session.cookie_httponly = 1`, `session.cookie_samesite = Lax`, `session.cookie_secure = ${SESSION_COOKIE_SECURE}`
- `.env.example`: Added `SESSION_COOKIE_SECURE` (default `0`; set to `1` on HTTPS deployments) and `APP_ENV` (set to `production` to activate startup guards)

**Redis authentication**
- `static/entrypoint.sh`: Builds `REDIS_CACHE_DSN` and `REDIS_SESSION_PATH` conditionally — includes `auth` parameter only when `REDIS_PASSWORD` is set, avoiding empty-password AUTH errors
- `static/php/php.ini`: Session save path now references `${REDIS_SESSION_PATH}` so Redis auth is included
- `static/pathfinder/config.ini`: Cache DSN now references `${REDIS_CACHE_DSN}`
- `compose.yml`, `compose.dev.yml`: `--requirepass "${REDIS_PASSWORD}"` passed to `pf-redis`; empty string disables auth in Valkey
- `.env.example`: Added `REDIS_PASSWORD` with guidance

**Production debug guard**
- `static/entrypoint.sh`: Warns to stderr when `APP_ENV=production` and `PF_DEBUG≥1` — prevents accidental stack-trace exposure on internet-facing deployments

#### pathfinder (submodule)

**F5: encrypt ESI access / refresh tokens at rest**
- `app/Lib/TokenCipher.php` (new): libsodium `crypto_secretbox` (XSalsa20 + Poly1305) helper. Versioned wire format `v1:base64(nonce||ciphertext_with_mac)`. Fresh 24-byte nonce per encryption from `random_bytes`; never reused. Key loaded from `TOKEN_ENCRYPTION_KEY` (32 bytes, 64 hex chars); `sodium_memzero()` wipes the key after each operation. Fail-closed: missing or malformed key throws.
- `app/Model/Pathfinder/CharacterModel.php`: added `set_esiAccessToken` / `set_esiRefreshToken` Cortex setters that encrypt before persistence — covers both write paths (`Sso::callbackAuthorization` `copyfrom()` and `getAccessToken()` refresh assignment). `getAccessToken()` rewritten to decrypt on read; the post-refresh `$accessToken = $this->esiAccessToken` (which would now be ciphertext) replaced with the plaintext from `$accessData->accessToken`.
- `app/environment.ini`: added `TOKEN_ENCRYPTION_KEY` to both `[ENVIRONMENT.DEVELOP]` and `[ENVIRONMENT.PRODUCTION]`.
- **Lazy migration:** `decrypt()` returns legacy plaintext (no `v1:` prefix) verbatim, so rows written before the deploy keep working until the next token refresh re-stores them encrypted. No DB migration script required for routine deploys.
- **Eager migration:** `static/scripts/migrate-tokens.php` (new, copied to `/usr/local/bin/`) encrypts every legacy plaintext row in one idempotent pass. Recommended after a v2→v3 upgrade so inactive characters' tokens don't sit plaintext in the DB indefinitely. Supports `--dry-run`.
- **Key rotation:** `static/scripts/rotate-token-key.php` (new, copied to `/usr/local/bin/` in the image) re-encrypts all rows from `OLD_TOKEN_ENCRYPTION_KEY` → `NEW_TOKEN_ENCRYPTION_KEY`. Supports `--dry-run`. Run during a maintenance window before swapping `.env`. Without re-encryption, rotation forces every active user through SSO re-login. See [MIGRATION-v2-to-v3.md](MIGRATION-v2-to-v3.md) for both procedures.

**Container changes for F5**
- `pathfinder.Dockerfile`: added `php83-sodium` to the runtime stage apk install; COPY both rotation + migration scripts to `/usr/local/bin/`.
- `static/pathfinder/environment.ini`: added `TOKEN_ENCRYPTION_KEY = $TOKEN_ENCRYPTION_KEY` for envsubst.
- `.env.example`: added `TOKEN_ENCRYPTION_KEY=""` with generation + rotation guidance.

**A4: PKCE (RFC 7636) for EVE SSO authorization flow**
- `app/Controller/Ccp/Sso.php`: PKCE layered on top of the existing confidential-client flow (`client_secret` stays). `rerouteAuthorization()` generates a `code_verifier` (43 base64url chars from 32 bytes of `random_bytes`), computes `code_challenge = BASE64URL(SHA256(verifier))`, embeds the verifier in the state map entry, and adds `code_challenge` + `code_challenge_method=S256` to the CCP auth URL. `callbackAuthorization()` extracts the verifier from the consumed state entry and passes it through `getSsoAccessData()` → `verifyAuthorizationCode()` where it is included as `code_verifier` in the POST body to `/v2/oauth/token`. ESI client unchanged (already passes `form_params` through). Legacy state map entries (no verifier field) fall back to no PKCE gracefully.
- `app/environment.ini`: Added `CCP_SSO_USE_PKCE = 1` to both `[ENVIRONMENT.DEVELOP]` and `[ENVIRONMENT.PRODUCTION]`. Set to `0` to disable PKCE without a code change (kill-switch if CCP rejects `code_verifier` on confidential clients).
- **Verified 2026-09-29:** live SSO (login.eveonline.com) accepts `code_verifier` alongside `client_secret`; login round trip succeeded with `CCP_SSO_USE_PKCE=1`.

**F6: multi-tab SSO login — replace single-slot state with per-tab map**
- `app/Controller/Ccp/Sso.php`: `SESSION.SSO.STATE` was a scalar; a second tab's login click overwrote it, causing the first tab's CCP callback to fail with "Invalid response". Now stored as a map `{state_token => {from, createdAt}}`, max 5 entries (oldest evicted on overflow). `SESSION.SSO.FROM` (post-login redirect target) embedded per-entry so each tab's callback reads its own redirect, not the last-written scalar. State entries are consumed (deleted from map) on use. Defensive `array_filter` discards any non-array entries from in-flight sessions that held the old scalar shape.

**A3: persist refresh token after refresh; log grant_type on SSO token failures**
- `app/Model/Pathfinder/CharacterModel.php`: `getAccessToken()` now persists `esiRefreshToken` from CCP's refresh response. Previously it was discarded — no-op if CCP doesn't rotate tokens, correct if CCP ever starts rotating. Redis lock deferred: production evidence suggests CCP does not rotate, so the concurrent-invalidation race may not exist. Revisit if `grant_type=[refresh_token]` failures cluster in SSO logs.
- `app/Controller/Ccp/Sso.php`: `requestAccessData()` failure log now includes `grant_type=[…]` tag for grep-ability. Lets us measure whether `refresh_token` grant failures occur and whether they cluster (indicating the race).

**C1: remember-me cookie rotation on login use**
- `app/Controller/Controller.php`: `getCookieCharacters()` now rotates the validator on every successful login (actual login path only — preview endpoint passes `$rotate=false`). Selector kept stable (no schema change). Original expiry preserved.
- Also splits the "expired OR mismatch → erase" branch: expired rows still erased; token mismatch on a non-expired row no longer erases the DB row, preventing a DoS where an attacker with a stale stolen cookie could log out the legitimate user after rotation.
- `app/Controller/Api/User.php`: preview call passes `$rotate=false`.

**A5: cookie auth audit — bump selector entropy**
- `app/Controller/Controller.php`: `setLoginCookie()` selector bumped from `random_bytes(12)` (96 bits) to `random_bytes(16)` (128 bits) to meet ≥16-byte threshold. Validator was already 16 bytes. All other checks passed: `hash_equals()` used for comparison, DB stores `hash('sha256', $validator)` not plaintext, F3 JAR defaults provide `HttpOnly`, `Secure`, and `SameSite=Lax` automatically. Cookie rotation on use is a new finding (C1) — tracked in PLAN_SSO_AUDIT.md, needs Opus review for concurrent-request edge case.

**A6: tighten log/tmp directory permissions**
- `pathfinder.Dockerfile`: `chmod 0766` → `chmod 0755` on `pathfinder/logs` and `pathfinder/tmp/` — removes world-write bit; PHP (running as `nobody`, directory owner) retains full write access.

**SSO: cache CCP JWKS in F3 to avoid per-login fetch (A1)**
- `app/Controller/Ccp/Sso.php`: `VolatileRuntimeStorage` (in-memory PHP array) was the Guzzle cache backend — reset every request, so JWKS was always fetched from CCP on each login callback. Added `getCcpJwkData()` F3 cache layer (1h TTL via Redis in production). On `kid`-invalid exception (CCP key rotation), cache is busted and JWKS re-fetched once automatically.

**SSO: remove dead code in getSsoAccessData (F7)**
- `app/Controller/Ccp/Sso.php`: Removed unreachable `else` branch (caller always passes non-empty `$authCode`). Simplified to a one-line passthrough to `verifyAuthorizationCode()`.

**SSO / cookie auth: replace deprecated CSPRNG (F4)**
- `app/Controller/Ccp/Sso.php`: `openssl_random_pseudo_bytes(12)` → `random_bytes(32)` for OAuth `state` (entropy bump: 96 → 256 bits).
- `app/Controller/Controller.php`: Both `openssl_random_pseudo_bytes` calls in cookie selector/validator generation replaced with `random_bytes`. Removed redundant `openssl_cipher_iv_length()` intermediate.

**SSO: refresh token redaction from logs (F3)**
- `app/Controller/Ccp/Sso.php`: Added `redactSecrets()` helper that masks `refresh_token`, `code`, and `client_secret` before logging. Applied to the `requestAccessData()` failure path where `print_r($requestParams)` previously exposed long-lived tokens to log files.

**SSO: JWT issuer and audience verification (F1 + F2)**
- `app/Controller/Ccp/Sso.php`: Fixed broken issuer check (`strpos() !== true` was always-true; replaced with `hash_equals`). Added missing audience (`aud`) and optional authorized-party (`azp`) verification against `CCP_SSO_CLIENT_ID`. Both checks now throw `UnexpectedValueException` on mismatch. `verifyCharacterData()` wraps the full verification in try/catch, returns `null` on any failure (caller `!empty()` guards trigger correctly instead of 500).

**Session fixation**
- `app/Controller/Api/User.php`: `session_regenerate_id(true)` called in `loginByCharacter()` after session data is written — prevents session fixation via pre-planted session cookie

**`/setup` defence-in-depth**
- `app/Controller/Setup.php`: Added `APP_PASSWORD` token check at the start of `init()` for all requests with an `action` param — second gate behind nginx Basic Auth; protects against Direct Request attacks and misconfigured reverse proxies

**User controller auth guard**
- `app/Controller/Api/User.php`: Added `beforeroute()` override with `PUBLIC_METHODS` allow-list (`getCookieCharacter`, `getCaptcha`, `logout`); all other methods now call `logoutCharacter()` and return 401 when no session exists — previously silently returned HTTP 200 with empty data

**WebSocket token HMAC signing**
- `app/Controller/Api/Map.php`: `getAccessData()` now generates `nonce.HMAC-SHA256(nonce:charId:sessionId, WS_TOKEN_SECRET)` instead of a bare random hex token; `sessionId` included in the TCP payload to the WS server
- `websocket/app/Component/MapUpdate.php`: `setConnectionAccess()` stores nonce + sessionId; `checkCharacterAccess()` and `checkMapAccess()` verify the HMAC with `hash_equals()` and session binding instead of plain string comparison — prevents replay of leaked tokens from a different session
- `compose.yml`, `compose.dev.yml`: `env_file: .env` added to `pf-socket` so it receives `WS_TOKEN_SECRET`
- `.env.example`: Added `WS_TOKEN_SECRET` with generation hint (`openssl rand -hex 32`)

#### websocket (submodule)

**Dependency CVEs**
- `composer.lock`: Bumped `symfony/http-foundation` 5.3.6 → 5.4.50 — resolves CVE-2025-64500 (PATH_INFO auth bypass, High)
- `composer.lock`: Bumped `guzzlehttp/psr7` 1.8.2 → 1.9.1 — resolves CVE-2023-29197 (header injection, Medium) and CVE-2022-24775 (header parsing, Medium)

---

### Fix: 10s lag on initial signature paste (issue #53)

- `app/Lib/Logging/Handler/SocketHandler.php`: Connection and write timeouts reduced from Monolog's 10s default to 2s. Write failures now caught — on `RuntimeException` the socket is immediately marked unavailable in the F3 cache so subsequent log writes within the same request skip the socket handler rather than each timing out independently.

---

### config/ vs static/ layout cleanup

- Drop redundant `config/pathfinder/config.ini` (byte-identical to static template) and its dev-only compose mount
- Drop `config/pathfinder/pathfinder.ini` dev-only override; dev now uses the same envsubst-rendered template as test and prod
- Move `static/redis/redis.conf` → `config/redis/redis.conf` and apply it consistently across all three compose files; prod no longer uses an inline `--appendonly yes` flag

---

### Map deletion tab persistence fix

- **JS** (`util.js`): `deleteCurrentMapData` now stamps a 5-second TTL in a `recentlyDeletedMapIds` guard. `updateCurrentMapData` and `setCurrentMapData` skip any map id in that set, preventing in-flight `mapUpdate` WebSocket messages or the periodic poll from resurrecting the just-deleted map before the tab removal completes.

---

### R2Z2 killboard poller hardening

- **JS**: all `fetch()` calls in the poll loop now use `AbortController` with explicit timeouts (20s for r2z2, 10s for sequence), preventing opaque `NetworkError` on hung connections
- **JS**: `AbortError` from page unload or `stopPoller()` is silently discarded rather than logged as an error
- **JS**: error logging now includes `seqId` and `e.name` for easier diagnosis
- **JS**: exponential backoff on consecutive poll errors (10s → 20s → 40s → 60s max); after 3 consecutive failures the sequence is resynced from `/api/Killboard/sequence`
- **PHP**: added `connect_timeout: 3` to Guzzle client in both `sequence()` and `r2z2()` to fail fast on DNS/TCP issues
- **PHP**: `r2z2()` now catches `\Throwable` (not just `GuzzleException`), logs via `error_log`, and returns **204** on upstream failure so the JS poll loop continues smoothly
- **PHP**: `sequence()` now catches `\Throwable` and logs upstream failures

---

### Default connection size from system class and wormhole type

New wormhole connections now get a default jump-mass class based on endpoint system security, and the class auto-updates when a signature's wormhole type is set.

- Connections with a **C1** endpoint default to **Medium** (`wh_jump_mass_m`); connections with a **C13** endpoint default to **Small** (`wh_jump_mass_s`). Most restrictive endpoint wins when both sides are constrained.
- When a wormhole signature linked to a connection is given a wormhole type (e.g. M001), the connection's mass class is updated automatically. K162 and typeless signatures are no-ops.
- `ConnectionModel`: added `jumpMassTypeFromMass()`, `setJumpMassType()`, `applyMassFromWormholeTypeId()`, `defaultMassFromEndpoints()`; `setAutoScopeAndType()` now appends the inferred default mass class.
- `SystemSignatureModel`: `afterInsertEvent`/`afterUpdateEvent` call `syncConnectionMass()` to push the wormhole type's mass class onto the linked connection. `beforeUpdateEvent` captures the pre-save typeId via mapper `initial` values to handle the case where the client clears typeId when linking a connection.
- `system_signature.js`: `syncConnectionMassType()` method re-renders the connection mass pill immediately after a signature typeId or connectionId save, without requiring a page refresh. Falls back to DataTables row cache for typeId when the server PATCH response returns `typeId=0` (happens when linking a connection in the same request that clears the type dropdown).

### Connection context menu reorder

"Preserve mass" moved below "change scope" in the right-click connection menu, grouping the structural options (scope, preserve mass) together after the status submenus.

---

### EOL phase states (wh_eol1 / wh_eol2 / wh_eol3)

Replaced the single `wh_eol` connection type with three distinct phases matching the game's lifecycle. Naming uses "Phase" prefix to stay audibly and visually distinct from the mass-status "Stage" terminology.

| Phase | Label | Time remaining | Map line |
|---|---|---|---|
| `wh_eol1` | Phase 1 (aging) | 1–4h | light pink |
| `wh_eol2` | Phase 2 (expiring) | 0–1h | pink (was EOL) |
| `wh_eol3` | Phase 3 (zombie) | past natural end | dark pink |

**Backend**
- `ConnectionModel`: added `wh_eol1/2/3` to type whitelist; `set_type()` resets `eolUpdated` on each phase transition (not just initial EOL); new nullable `nominalLifespan` INT column (seconds, NULL = 24h default).
- `Cron/MapUpdate`: `deleteEolConnections` expiry is now per-phase: Ph1 4h+20%, Ph2 1h+20%, Ph3 20% of nominal lifespan. `deleteExpiredConnections` uses `nominalLifespan × 1.2` instead of a fixed constant.
- `AbstractEveScoutController`: auto-detected EOL now maps `estimatedEol` hours to the correct phase type.
- Config: `EXPIRE_CONNECTIONS_EOL` + `EXPIRE_CONNECTIONS_WH` replaced by `EXPIRE_CONNECTIONS_NOMINAL_DEFAULT` (86400s).
- Old `wh_eol` DB rows are backwards-compatible: `getData()` maps them to `wh_eol1` on read.

**Frontend**
- Context menu: "toggle EOL" → "EOL phase" submenu with Phase 1/2/3 options; icons progress hourglass-start → half → end.
- Map overlay: shows phase label (`Ph.1 / Ph.2 / Ph.3`) alongside elapsed time.
- CSS: three distinct shades of pink/dark-pink for the map line and sidebar pill.

**Note**: `nominalLifespan` is not yet auto-populated from linked signatures; all connections default to 24h until a follow-up adds that sync.

---

### Route settings: per-phase EOL filtering

Route search dialogs now expose three individual EOL phase checkboxes (aging / expiring / zombie) instead of the previous single "End of life" toggle, allowing users to route through early-phase holes while excluding zombies.

- `public/templates/dialog/route.html`, `route_settings.html`: replaced single `wormholesEOL` checkbox with `wormholesEOL1` (aging, 1–4h) / `wormholesEOL2` (expiring, 0–1h) / `wormholesEOL3` (zombie, past end); all cascade from the master Wormholes checkbox
- `js/app/ui/module/system_route.js`: wired three phase keys throughout rowData, routeData, settings save and find-route callbacks; `showSettingsDialog` now merges `{wormholesEOL1:1, wormholesEOL2:1, wormholesEOL3:1}` defaults into Mustache template data so missing localStorage keys render as `1` not `""` (which coerces to `0` under loose equality and incorrectly unchecks the boxes); save callbacks use `0` as the missing-key default (matching `wormholesReduced`/`wormholesCritical` pattern) so unchecked boxes persist correctly
- `app/Controller/Api/Rest/Route.php`: removed `wormholesEOL` / `$includeEOL` / `eolUpdated IS NULL` path; each unchecked phase appends its type (`wh_eol1/2/3`) to `$excludeTypes`, feeding the existing `NOT REGEXP` SQL clause

---

### Fixes and features

#### pathfinder-containers

**Deployment simplification — bake ini files into image**
- `static/pathfinder/config.ini`, `static/pathfinder/pathfinder.ini`: Moved from `config/pathfinder/` into `static/pathfinder/` — now `COPY`'d into the image at build time alongside `environment.ini`
- `pathfinder.Dockerfile`: Added `COPY` lines for `templateConfig.ini` and `templatePathfinder.ini`
- `compose.yml`, `compose.test.yml`: Removed volume mounts for `config.ini` and `pathfinder.ini` — only `plugin.ini` remains mounted at runtime
- `.env.example`: Added `SERVER_NAME` with explanation (used as cache key seed and ESI User-Agent); all deployment-specific variables are now documented
- All deployment-specific values in `pathfinder.ini` (`PF_INSTALL_NAME`, `PF_REGISTRATION_STATUS`, `PF_SUPER_ADMIN_ID`, `PF_LOGIN_WHITELIST_*`) and `environment.ini` (`PF_DEBUG`) are now supplied via `.env` only — operators no longer need to edit any ini files

**Traefik v3.6.1**
- `compose.yml`, `compose.test.yml`: Bumped Traefik `v3.6` → `v3.6.1` — required for Docker API version auto-negotiation
- `compose.yml`, `compose.test.yml`: Dropped exposed port `8080` (dashboard) — not needed on internet-facing hosts; removed `--api.insecure=true` flag
- `compose.yml`, `compose.test.yml`: Removed redundant per-router HTTP→HTTPS redirect middleware labels — entrypoint-level redirect (`redirections.entryPoint`) already handles it; adopted unquoted label style

#### pathfinder (submodule)

**Static data: SQL patch files consolidated into eve_universe.sql**
- `export/sql/eve_universe.sql`: All patch files merged into the canonical dump — Zarzakh region/constellation/system/stargates/types appended as executable SQL (runs while `FOREIGN_KEY_CHECKS=0` is still active); `pochven_and_trailblazer.sql` and `wormhole_lifespan_fix.sql` were already baked into previous dump rows.
- `export/sql/zarzakh.sql`, `pochven_and_trailblazer.sql`, `wormhole_lifespan_fix.sql`: Deleted — no longer needed.
- `export/sql/eve_universe.sql.zip`: Regenerated.

**Static data: wormhole lifetime and attribute fixes**
- `export/sql/wormhole_lifespan_fix.sql`: Expanded to cover all identified issues — frigate WHs (A009/C008/E004/G008/Q003/Z006/M001/L005) corrected from 16h → 4.5h; Pochven exits (R081/U372/X450) corrected from 16h → 12h; C729 variant 56562 corrected (lifetime + mass values); missing attributes inserted for J377, J492, I078, L687, O546, F216 (56543). Confirmed against SDE 2025-07-07 and jambeeno.com/holes.
- `export/csv/wormhole.csv`: Added C729, F216, I078, J377, J492, L687, O546, R081, U372, X450.
- `export/sql/eve_universe.sql.zip`: Refreshed from running database with all fixes applied.

**Feature: Unknown system node placeholder**

Maps with "Allow Unknown systems" enabled can now add `???` placeholder nodes for unscanned wormhole destinations before jumping through. Addresses [#188](https://github.com/goryn-clade/pathfinder/issues/188) and [#159](https://github.com/goryn-clade/pathfinder/issues/159).

- `app/Model/Pathfinder/SystemModel.php`: `systemId` made nullable; new `securityClass` VARCHAR field added (Cortex auto-migrates); `validate_systemId()` accepts null; `getStaticSystemData()` synthesises a stub (`name='???'`, `security=securityClass`) when `systemId` is null — single chokepoint blocking all ESI calls; `getStructuresData()` returns `[]` for unknown systems; `getData()` exposes `isUnknown` and `securityClass`
- `app/Model/Pathfinder/MapModel.php`: New `allowUnknownSystems` DT_BOOL field (default 0); `getNewSystem()` accepts `?int $systemId, ?string $securityClass` — skips CCP lookup for null; user position tracking skips null systemId
- `app/Model/Pathfinder/ConnectionModel.php`: `setAutoScopeAndType()` skips `searchRoute()` when either endpoint's `systemId` is null; defaults to `wh` scope
- `app/Controller/Api/Rest/System.php`: `put()` accepts null `systemId` when `allowUnknownSystems` is enabled; always hard-deletes unknown systems (bypasses persistent-alias/signature retention checks)
- `app/Controller/Api/Map.php`: All three `searchRoute()` call sites guarded — skip route calculation when either systemId is null
- `app/Controller/Api/Rest/Route.php`: `setDynamicJumpData()` skips connections involving null systemIds when building jump graph
- `js/app/module_map.js`: `pf:renderSystemModules` suppresses all scope modules for unknown systems; `pf:updateSystemModules` returns early for unknown systems
- `js/app/map/map.js`: Unknown nodes render with a security-class-coloured dashed border, `$gray-light` name text, and `???` label; `pf-system-unknown` class applied; `parseInt(data.systemId)` null-safe in two locations; "Set destination" skipped for unknown systems
- `js/app/map/system.js`: "Unknown" checkbox in add-system dialog (right column, below Rally point); toggles between CCP system select and security class picker; region label suppressed for unknown systems
- `js/app/ui/module/system_signature.js`: When a signature's connection is changed away from an unknown system, a confirm prompt offers to delete the now-orphaned unknown node and its connection
- `js/app/ui/dialog/map_settings.js`: `allowUnknownSystems` checkbox wired alongside `trackAbyssalJumps`
- `public/templates/dialog/map.html`: "Allow Unknown systems" checkbox added to map settings
- `public/templates/dialog/system.html`: "Unknown" checkbox (right column) and security class `<select>` (C1–C6, C12, C13, C17, H, L, 0.0, T) added
- `sass/layout/_map.scss`: `.pf-system-unknown` — dashed border and `$gray-light` name text for unknown nodes

**Feature: Themes — extended coverage**
- `sass/_themes.scss`: Map canvas background (`pf-map-tab-content-area-map`, `.pf-map`) now themed in both light and high-contrast modes via `--pf-map-bg`; system nodes (`pf-system`, `pf-system-head-name`, `pf-system-head-expand`, `pf-system-body`) themed via `--pf-system-bg/border/text`; DataTables rows themed via `--pf-table-row` / `--pf-table-row-alt` (covers both Bootstrap `.table-striped` and DataTables own stripe/hover)

**Feature: Alliance map enhancements**
- `app/Controller/Admin.php`: `afterroute()` now initialises `registrationStatusButton` and `registrationStatusTitle` — prevents PHP 8 NOTICE when `/admin/login` renders `sso.html` without those variables set; `initMaps()` now queries `AllianceMapModel` for SUPER admins and shows alliance maps in `/admin/maps` grouped by alliance name; empty-state notification updated to cover both map types; `tplLogged` now always initialised to `false` in `beforeroute()` — prevents PHP 8 undefined-variable NOTICE when character is not an admin
- `app/Controller/Api/Rest/Map.php`: Alliance map deletion now restricted to SUPER role — any other character gets a 401; mirrors the existing `map_delete` right check for corporation maps
- `public/templates/admin/maps.html`: Added "Alliance maps" section below corp maps table, rendered only when alliance maps exist
- `public/templates/admin/notification.html`: Guard `@notification->title` access with a null check — prevents PHP 8 NOTICE when no notification is set

**Fix: Pasting multiple structures only persists the last one**
- `app/Model/Pathfinder/AbstractPathfinderModel.php`: `reset()` now calls `parent::reset()` — previously only cleared `$fieldChanges`, leaving the Cortex mapper state intact. Cortex's `getRelInstance()` returns a Registry-cached singleton for each relation type, so `saveStructure()` was reusing the same `CorporationStructureModel` instance with its `_id` still set from the previous iteration. Iterations 2 and 3 were doing `UPDATE` on the existing junction row instead of `INSERT`, leaving only one `corporation_structure` record (for the last structure). `getStructuresData()` uses an EXISTS subquery on that junction table, so only the last structure was returned by `updateUserData`, causing the JS to delete the others.

**Security: Upgrade firebase/php-jwt v6 → v7 (CVE-2025-45769)**
- `composer.json`, `composer.lock`: Bumped `firebase/php-jwt` from `v6.11.1` to `v7.0.5` — resolves CVE-2025-45769 (weak encryption, low severity). No API changes required in `Sso.php` — `JWT::decode()` and `JWK::parseKeySet()` signatures are unchanged; v7 adds only stricter numeric validation on `iat`/`nbf`/`exp` claims and a 2048-bit RSA key minimum.

**Fix: Signature type dropdown not opening on arrow click**
- `js/app/ui/form_element.js`: `initSignatureTypeSelect` now suppresses the spurious `select2:opening` that fires during `_bindAdapters` init (via a one-shot `preventDefault` handler), preventing the dropdown from being in an already-open state when the user clicks the ▼ arrow; also guards against accidental item selection on the `mouseup` that immediately follows a `mousedown`-triggered open

**Fix: `updateSovereigntyData` cron NOTICE on missing `length` param**
- `app/Cron/Universe.php`: `array_slice($ids, $offset, $params['length'])` → `$params['length'] ?? null` — `getParams()` only sets `length` when provided via CLI or last exec state; passing `null` to `array_slice` is the correct "no limit" default; the bare key access caused an F3-fatal NOTICE on every normal cron run

**Fix: MapUpdate cron crashes with TypeError on scalar INI values**
- `app/Lib/Config.php`: `getMapsDefaultConfig()` now guards with `is_array()` before calling `arrayChangeKeyCaseRecursive()` — scalar lookups like `getMapsDefaultConfig('private.lifetime')` were passing an `int` to a PHP 8 strict `array` type hint, causing a TypeError 500 on every cron execution

**Fix: 504 gateway timeout causes logout instead of retry**
- `static/nginx/site.conf`: `fastcgi_read_timeout` reduced from 600s to 40s for all PHP; `/setup` location block retains the 600s override for long-running `buildIndex` operations
- `static/php/fpm-pool.conf`: Added `request_terminate_timeout = 35s` (was erroneously placed in `php.ini` where it is silently ignored as a PHP-FPM pool directive)
- `static/php/php.ini`: Removed misplaced `request_terminate_timeout`; added `max_execution_time = 30`
- `js/app/mappage.js`: `handleAjaxErrorResponse` now treats HTTP 504 and network-abort (status 0) as transient — shows a "Connection timeout — retrying…" notification, sets program status offline, and reschedules both map and user update pings after 10 s instead of triggering `pf:shutdown`/logout

**Security: SQL injection fix in Route API + error text redaction**
- `app/Controller/Api/Rest/Route.php`: `excludeTypes` parameter was concatenated unsanitized into a REGEXP SQL clause, enabling error-based SQL injection via `ExtractValue()`. Values are now validated against `ConnectionModel::getConnectionTypeWhitelist()` before use — any value not in the whitelist is silently dropped.
- `app/Model/Pathfinder/ConnectionModel.php`: Exposed `$connectionTypeWhitelist` via new `public static getConnectionTypeWhitelist()` accessor so Route.php can reference the canonical list without duplication.
- `app/Controller/Controller.php`: `showError()` now redacts the raw DB error text when `DEBUG < 1`, returning a generic `"An internal error occurred"` message instead. Previously only the stack trace was suppressed; the DB error string (which provides the oracle for error-based exfiltration) was still returned to the client. Set `PF_DEBUG=0` in production `.env` to activate.

**Feature: Granular K162 signature options**
- `js/app/init.js`: Replaced `incomingWormholes` with `incomingWormholesGeneric` (grouped labels: C1/2/3, C4/5, C6, H, L, 0.0, Thera, Trig, Drifter) and `incomingWormholesSpecific` (per-class: C1–C6, H, L, 0.0, Thera, T Pochven, C14–C18 drifter holes)
- `app/Model/Pathfinder/MapModel.php`: New `granularK162` DT_BOOL field (default 0); exposed in `getData()`
- `js/app/ui/dialog/map_settings.js`: `granularK162` checkbox wired alongside `allowUnknownSystems`
- `public/templates/dialog/map.html`: "Granular K162" checkbox added to map settings
- `js/app/ui/module/system_signature.js`: Incoming WH optgroup now built outside the sig-type cache; `getSignatureTypeOptions()` accepts `granularK162` flag and selects the appropriate source list; `getSignatureTypeOptionsBySystem()` passes the flag through

**Feature: Drifter hole wormhole sig types and auto-alias**
- `js/app/conf/signature_type.js`: Added `drifterWH` wormhole group (Z647/D382/O477/Y683/N062/R474 — C1–C6) to all five drifter hole classes (C14–C18); previously only combat sites were defined
- `app/Model/Pathfinder/SystemModel.php`: `afterInsertEvent()` now auto-sets the alias for the five drifter hole systems on first add to a map (31000001 → Sentinel MZ, 31000002 → Liberated Barbican, 31000003 → Sanctified Vidette, 31000004 → Conflux Eyrie, 31000006 → Azdaja Redoubt)

**Feature: Native Discord embeds**
- `app/Lib/Logging/Handler/AbstractWebhookHandler.php`: Added `getPostData()` override hook; added `getAttachmentColorInt()` helper; added cURL error/timeout logging to `write()`; removed unused `$response` variable
- `app/Lib/Logging/Handler/DiscordMapWebhookHandler.php`: Full rewrite — native Discord `embeds` payload with author avatar, colour-coded title, code-block description, and optional extra fields; bypasses Slack compat path entirely
- `app/Lib/Logging/Handler/DiscordRallyWebhookHandler.php`: Full rewrite — native Discord embed with System/Region/Security/Wormhole/Effect/TrueSec/Alias/Description/Map Link fields; removes the erroneous `Markdown\n` prefix bug
- `app/Model/Pathfinder/MapModel.php`: `getDiscordWebHookConfig()` — removed `/slack` suffix from webhook URL (was routing through Slack compat endpoint)
- `public/templates/dialog/system_rally.html`: Removed mail poke checkbox and status indicator (SMTP removed in Phase 2)

**Enhancement: Maintainer info update**
- `public/templates/dialog/credit.html`: Removed URL row (`pathfinder-w.space`), Media row (YouTube), donation heading, Patreon/PayPal buttons, and "By Exodus 4D" attribution; updated Repository link to `goryn-clade/pathfinder`; License row retained
- `public/templates/view/login.html`: Replaced personal "About Me" content with community-focused text pointing to the goryn-clade repo; updated footer copyright to "Goryn Clade"; removed YouTube from footer social links; updated all `exodus4d/pathfinder` issue tracker links to `goryn-clade/pathfinder`; cleaned up first-person FAQ answers

**Enhancement: Account settings simplification**
- `app/Model/Pathfinder/UserModel.php`: Removed `email` field and `validate_email()` — email column stays in DB but is no longer read or written
- `app/Controller/Api/User.php`: Removed captcha requirement from `saveAccount()` — username now saves directly on submit; captcha still required for account deletion
- `public/templates/dialog/settings.html`: Removed email display/edit rows and captcha image/input from the Account tab
- `js/app/ui/dialog/account_settings.js`: Removed captcha config, `show.bs.modal` captcha init, and captcha refresh calls from save/error handlers

**Fix: README typo**
- `README.md`: Corrected `goryn-clayde` → `goryn-clade` in issue tracker link

---

#### pathfinder_esi — v3.0.15 → v3.0.18 (security audit)

**Security: redact sensitive headers in GuzzleLogMiddleware (v3.0.16)**
- `app/Lib/Middleware/GuzzleLogMiddleware.php`: Added `SENSITIVE_HEADERS` class constant (`['authorization', 'set-cookie', 'proxy-authorization', 'cookie']`); added `redactHeaders(array $headers): array` helper that replaces sensitive header value arrays with `['[REDACTED]']`; wired into both `logRequest()` (`requestHeaders` key) and `logResponse()` (`responseHeaders` key) — `Authorization: Bearer <token>` no longer reaches the log callback under any flag combination, including `log_request_headers = true`

**Security: strip Bearer token from serialized CacheEntry (v3.0.16)**
- `app/Lib/Middleware/Cache/CacheEntry.php`: `__sleep()` was serialising ALL object properties including `$this->request` — a PSR-7 `Request` object whose private `$headers` array contains `Authorization: Bearer <token>`; fixed by stripping headers named in a new `SENSITIVE_REQUEST_HEADERS` constant (`['Authorization']`) from the request clone before returning the property list; tokens no longer stored at rest in Redis or Filesystem cache backends (5–30s TTL, but token-at-rest in a shared cache is a real exposure)

**Security: `#[\SensitiveParameter]` on all token and credential parameters (v3.0.16)**
- `app/Client/AbstractApi.php`, `app/Client/Ccp/Sso/Sso.php`, `app/Client/Ccp/Esi/Esi.php`: Applied PHP 8.2 `#[\SensitiveParameter]` attribute to every parameter named `$accessToken`, `$refreshToken`, `$credentials`, `$code` — redacts token values from PHP stack traces logged on exception; no behaviour change

**Security: warn when disabling TLS verification or enabling wire debug (v3.0.16)**
- `app/Client/AbstractApi.php`: `setVerify(false)` and `setDebugRequests(true)` now emit a `warning`-level log via the configured logger when called with the unsafe value; `setDebugRequests(true)` enables Guzzle `debug` mode which dumps the full cURL wire transcript — including `Authorization` headers and POST bodies — to STDOUT; the warning surfaces this risk at configuration time so it is visible in logs rather than silently active in production

**Security: guard SSO response formatters against non-object bodies (v3.0.16)**
- `app/Client/Ccp/Sso/Sso.php`: All three formatters (`getAccessRequest`, `verifyAuthorizationRequest`, `getJwksRequest`) used `if(!($body->error ?? null))` which entered the success branch when `$body` is null (network error path), then attempted to construct a token object from null data; replaced with `is_object($body) && !($body->error ?? null)` — null or array responses now fall through to the error branch

**PHP 8 cleanup: extract `RequestConfig::isErrorBody()` helper (v3.0.17)**
- `app/Lib/RequestConfig.php`: New `public static isErrorBody(mixed $body): bool` centralises the `is_object($body) && ($body->error ?? null)` guard; returns false for null, arrays, and objects without a truthy `error` property
- `app/Client/Ccp/Esi/Esi.php`: 40 inline occurrences of the pattern replaced with `RequestConfig::isErrorBody($body)` / `!RequestConfig::isErrorBody($body)` — eliminates the series of PHP 8 `$body->error` patches accumulated across v3.0.7–v3.0.12; behaviour is bit-for-bit identical

**PHP 8 cleanup: replace deprecated `GuzzleHttp\Promise\rejection_for` (v3.0.17)**
- `app/Lib/Middleware/GuzzleLogMiddleware.php`: `\GuzzleHttp\Promise\rejection_for($reason)` → `\GuzzleHttp\Promise\Create::rejectionFor($reason)` — top-level function deprecated in Promises 1.5, removed in 2.0; full codebase sweep confirmed this was the only deprecated promise function in use

**PHP 8 cleanup: typed properties in AbstractApi (v3.0.17)**
- `app/Client/AbstractApi.php`: 31 class properties converted from `@var`-docblock-only to PHP typed declarations; key additions: `private ?WebClient $client = null`, `private string $url = ''`, `private float $timeout`, `private bool $verify = true`, `private ?\Closure $getCachePool = null`, `protected ?ConfigInterface $config = null` — `$config` required an explicit `= null` default because nullable typed properties without a default are "uninitialised" (not null) in PHP 8 and throw on read; 5 union-typed properties left untyped (`$decodeContent bool|array|string`, `$proxy null|string|array`, `$debugRequests bool|resource`, `$getLog`, `$isLoggable`)

**Tooling: PHPStan level-5 static analysis with baseline (v3.0.18)**
- `phpstan.neon` (new): level 5, `treatPhpDocTypesAsCertain: false`, `bootstrapFiles: stubs/pathfinder.stub.php`, `includes: phpstan-baseline.neon`
- `stubs/pathfinder.stub.php` (new): minimal PHPStan bootstrap stubs for the three cross-project runtime dependencies (`\Prefab`, `lib\logging\LogInterface`, `Exodus4D\Pathfinder\Data\Mapper\AbstractIterator`) — not autoloaded; only used by static analysis to suppress `class.notFound` errors for deps that live in the parent pathfinder project's vendor; properties and return types deliberately left untyped where child mappers override without annotations to avoid non-ignorable `property.missingNativeType` / `method.childReturnType` errors
- `phpstan-baseline.neon` (new): 32 pre-existing errors baselined to establish a green floor without a whole-codebase cleanup; `vendor/bin/phpstan analyse` reports 0 errors; notable baselined items: `newErrorResponse(bool $json, string given)` type mismatch (all 6 callers pass `getAcceptType()` string; PHP loose-coerces to `true` — correct by accident), `substr(int $statusCode)` in status helpers (PHP 8.1+ deprecation), duplicate `'updated_at'` key in `EveScout\Connection::$map` (second declaration silently wins; state mapping is dead), `ApiInterface::DEFAULT_BATCH_CONCURRENCY` constant missing from interface (declared on `AbstractApi` only)
- `phpstan/phpstan: ^2.1` added to `require-dev` in `composer.json`

**Tooling: GitHub Actions CI; PHP 8.2 / 8.3 / 8.4 test matrix (v3.0.18)**
- `.github/workflows/ci.yml` (new): triggers on push + PR; matrix PHP 8.2, 8.3, 8.4; steps: `composer install --prefer-dist --no-progress` → `find app -name '*.php' | xargs php -l` → `phpstan analyse --no-progress --memory-limit=512M`; cross-project deps are not declared in `composer.json` so install succeeds standalone; PHPStan uses bootstrap stubs for the missing deps; PHP 8.4 is included to surface the four `parameter.implicitlyNullable` deprecations (baselined) as CI log warnings ahead of PHP 8.4 adoption
- `README.md`: PHP requirement updated `>=7.2` → `>=8.2`; install snippet version updated `v2.1.4` → `^3.0`

#### pathfinder_esi — v3.0.13 → v3.0.14

- v3.0.14: Added `getCharactersAffiliationRequest()` — new public-facing callable (`getCharactersAffiliation`) for per-login affiliation refresh, reusing the existing `/v1/characters/affiliation/` POST endpoint and `Affiliation` mapper

#### pathfinder (submodule)

**Fix: Character corporation not updating after corp change**

Root cause: `updateCharacter()` set `corporationId` via a FK assignment that silently failed when the new corporation row didn't yet exist in the local DB. `AbstractModel::save()` swallows `DatabaseException`, so the FK violation was never surfaced. The character's `lastLogin`/`updated` timestamps still advanced (from a separate `touch('lastLogin')` call in `loginByCharacter()`), masking the failure.

- `app/Model/Pathfinder/CharacterModel.php`: Added `affiliationUpdated` nullable timestamp column (requires migration); added `updateAffiliation()` — fetches corp/alliance from ESI via the new `getCharactersAffiliation` endpoint, applies a 1-hour TTL gate, guards against FK constraint failure by verifying the corporation model is valid before assigning it to the character, logs all failure paths to `sso.log`; removed now-orphaned `corporationId`/`allianceId` assignments from `updateFromESI()`
- `app/Controller/Ccp/Sso.php`: Removed affiliation lookup from `getCharacterData()` (now only fetches basic character data); removed corp/alliance assignment from `updateCharacter()`; wired `updateAffiliation()` into SSO callback (after `updateCharacter()`) and character-switch path (after `updateFromESI()`), both before `isAuthorized()` check
- `app/Controller/Controller.php`: Wired `updateAffiliation()` into cookie login path after character reload, before `isAuthorized()` check
- `composer.json`, `composer.lock`: Bumped `goryn-clade/pathfinder_esi` `3.0.13` → `3.0.14`

**Fix: Crash on route calculation for systems absent from local DB (e.g. Zarzakh)**
- `app/Controller/Api/Rest/Route.php`: `getSystemInfoBySystemId()` now returns `null` when the system is not in `$nameArray` — previously accessed `$this->nameArray[$systemId]` without a null guard, causing two PHP 8 NOTICEs (escalated to 500) for systems like Zarzakh (30100000) that are absent from the DB dump

**Fix: TypeError crash in system route module when server returns no route data**
- `js/app/ui/module/system_route.js`: `.then()` handler now guards with `Array.isArray(payload.data.routesData)` before invoking the callback — previously a 200 response with no `routesData` key caused a TypeError that fell into `.catch()` as a plain `Error` object; `.catch()` handler now guards `payload.data.jqXHR` with a ternary — prevents crash when `payload` is a plain `Error` with no `jqXHR` property

**Fix: TypeError in `updateMapByCharacter` when location data is empty**
- `app/Controller/Api/Map.php`: Added `isset($currentPosition['systemId'])` guard before comparing `$targetSystemId` — `$currentPosition` comes from `$newSystemPositions['location'] ?? []` and may be empty, causing an undefined array key notice escalated to 500

#### pathfinder_esi — v3.0.7 → v3.0.12

- v3.0.7: Removed `getStatusRequest()` and `meta.status` spec entry — `https://esi.evetech.net/status.json` no longer exists; CCP removed per-route health reporting
- v3.0.8–v3.0.12: Fixed PHP 8 `$body->error` access across all 39 ESI response handlers in `Esi.php` — PHP 8 warns on property access on non-objects (arrays return E_WARNING) and on missing properties on stdClass (E_WARNING); guarded with `is_object($body) && ($body->error ?? null)` pattern; also guarded bare `= $body->error` assignments with `?? null`

#### pathfinder (submodule)

**PHP 8 undefined array key fixes — live testing (browser smoke tests)**

F3 escalates all PHP NOTICEs to HTTP 500. The fixes below were discovered via live browser testing and resolve undefined array key warnings that are fatal under PHP 8.

- `app/Model/Pathfinder/CharacterModel.php`: `isOnline()` — `$onlineData['online']` → `?? false`; `updateLog()` — `$additionalOptions['markUpdated']` → `?? false`; `addLogHistoryEntry()` — `$historyLog['system']['id']` and `$historyLogPrev['system']['id/name/alias']` all guarded with `?? null`
- `app/Controller/Api/Map.php` (`updateMapByCharacter`): `$newSystemPositions['defaults']` and `['location']` → `?? []`
- `app/Model/Pathfinder/ConnectionModel.php`: `getData()` and `beforeInsertEvent()` — `json_decode($this->get('type', true) ?? 'null')` to guard null passed to `json_decode`; `set_endpoints()` — `$endpointsData['source']` and `['target']` → `?? []`; `setEndpointData()` — `$endpointData['types']` → `?? []`
- `app/Model/Pathfinder/SystemSignatureModel.php` (`set_connectionId`): widened type declaration to `ConnectionModel|int|null` — nullable connection passed from `ConnectionModel::setEndpointData()`
- `app/Controller/Api/Rest/Connection.php`: `$addData`/`$filterData` top-level keys → `?? []`; `scope`, `type`, `disableAutoScope` option keys guarded
- `app/Controller/Api/Rest/System.php`: `$systemData['statusId']` → `?? 0`
- `app/Controller/Api/Rest/Signature.php`: `deleteOld`, `deleteConnection` (×2) → `?? false`
- `app/Controller/Api/Rest/SignatureHistory.php`: `stamp` → `?? ''`
- `app/Controller/Api/Rest/Structure.php`: `$requestData['id']` → `?? 0`; `$structureData['name']` → `?? ''`; `$structureData['systemId']` → `?? 0`
- `app/Controller/Api/Rest/SystemGraph.php`: `$requestData['systemIds']` → `?? []`
- `app/Controller/Api/Rest/Log.php`: `$requestData['connectionId']` → `?? 0`
- `app/Controller/Api/Rest/Map.php`: `mapCharacters`, `mapCorporations`, `mapAlliances` keys → `?? []`
- `app/Controller/Api/Rest/SystemSearch.php`: `$requestData['page']` → `?? 1`
- `app/Controller/Api/Rest/AbstractEveScoutController.php`: `wh_exits_outward` → `?? false`; `wh_type` → `?? ''` (×2); `estimatedEol` → `?? 0`; `jumpMass` → `?? ''`; `eveScoutSignature['name']` → `(?? null) ?: null` (×2)
- `app/Controller/Api/Rest/Route.php`: `$routeData['wormholesTurnur']` → `?? false` in `post()` filter passthrough
- `app/Controller/Api/System.php`: `$destData` → `?? []`; `clearOtherWaypoints`/`first` → `?? false`; `$response['error']` → `?? ''`; `$rallyData['systemId']` → `?? 0`; rally poke flags → `?? '0'`; `$rallyData['message']` → `?? ''`
- `app/Controller/Api/User.php`: `$data['cookie']` → `?? ''`; `$data['deleteCookie']` → `?? false`; `$data['targetId']` → `?? 0`; `$response['error']` → `?? ''`
- `app/Controller/Api/Setup.php` (`buildIndex`/`clearIndex`): `type`, `countAll`, `count`, `offset` keys → `?? ''/0`
- `app/Controller/Api/GitHub.php`: `$release['name']` → `?? ''`; `$release['body']` → `?? ''`
- `app/Cron/CcpSystemsUpdate.php`: `$params['offset']` / `['length']` → `?? 0`
- `app/Cron/Universe.php`: `$params['type']` → `?? ''`; `$params['offset']` / `['length']` → `?? 0`

**Feature: Turnur connections in route search**

- `app/Controller/Api/Rest/Route.php`: `setTheraJumpData()` was including all EVE Scout connections without filtering; refactored into shared `buildEveScoutJumpData(int $hubSystemId, string $cacheKey): array` that filters by source/target system ID; `setTheraJumpData()` now delegates to it with `THERA_SYSTEM_ID = 31000005`; added `setTurnurJumpData()` using same helper with `TURNUR_SYSTEM_ID = 30002086`; both called in `searchRouteCustom()` and `searchRouteESI()`; added `wormholesTurnur` to `post()` filter passthrough
- `public/templates/dialog/route.html`: added Turnur checkbox (`#form_connections_turnur`, `name="wormholesTurnur"`) alongside Thera checkbox
- `public/templates/dialog/route_settings.html`: added Turnur checkbox and `$(document).ready` initialisation from `routeSettings.wormholesTurnur`
- `js/app/ui/module/system_route.js`: added `wormholesTurnur` to rowData fallback, routeData passthrough, routeSettingsData parsing, and routeDialogData parsing; Turnur checkbox enabled/disabled and checked/unchecked in `setDialogObserver()` alongside Thera

**Feature: Migrate killstream from deprecated WebSocket to R2Z2 HTTP polling API**

The zKillboard WebSocket (`wss://zkillboard.com/websocket/`) was shut down. The live killstream now uses the R2Z2 HTTP polling API (`r2z2.zkillboard.com/ephemeral/`).

- `app/pathfinder.ini` / `config/pathfinder/pathfinder.ini`: added `ZKILLBOARD_R2Z2 = https://r2z2.zkillboard.com/ephemeral` config key
- `app/Controller/Api/Killboard.php` (new): PHP proxy controller to work around CORS restrictions on R2Z2; `sequence()` proxies `/sequence.json` with 5s F3 cache; `r2z2()` proxies `/{sequenceId}.json`, returning 204 (not 404) for not-yet-available sequences to suppress log noise
- `static/nginx/site.conf`: added `location ^~ /api/Killboard/r2z2/` block with `access_log off` to suppress high-frequency polling requests from nginx access logs
- `app/Model/Pathfinder/UserModel.php`: fixed three PHP 8 undefined array key errors in `getSessionCharacter()` — `$currentSessionUser['ID']` → `?? null`; `$sessionCharacters[0]` → `reset($sessionCharacters)`; `$data['ID']` → `?? 0`
- `js/app/ui/module/system_killboard.js`: replaced `initWebSocket()` with R2Z2 poller — `initPoller()`, `pollNext()`, `stopPoller()`, `adaptR2z2Response()`; one static poller shared across all module instances; 6s back-off on 204 (no kill yet); stale-sequence resync after 5 consecutive 204s; tab-visibility pause with deduplicated `visibilitychange` listener; `pollInFlight` guard prevents concurrent fetches; `adaptR2z2Response()` flattens R2Z2's `{esi, zkb}` envelope to the flat format `cacheWsResponse()` and `onWsMessage()` expect
- `js/app/ui/module/system_killboard.js`: removed `/npc/0/` filter from historical kills REST API URL — NPC kills now included in both historical and live streams
- `js/app/ui/module/system_killboard.js`: added "NPC kills" checkbox to stream filter options panel; defaults to enabled; `filterKillmailByStreams()` extended to accept `zkbData` and gate on `zkbData.npc`; same filter applied to historical kills in `showKills()` before the ESI fetch
- `js/app/ui/module/system_killboard.js`: NPC attacker portrait now shows EVE default portrait (`characters/1/portrait`) instead of broken `src="#"` when `character_id` is 0
- `js/app/ui/module/system_killboard.js`: live stream kills from systems not on any map (e.g. 'all' stream) now show the system name — `onWsMessage()` is async and falls back to an ESI `/universe/systems/{id}/` lookup with permanent in-memory cache when `MapUtil.getSystemData()` returns nothing
- `js/app/worker/map.js`: guarded both `socket.send()` call sites with `if(socket)` null check — prevents crash when a `ws:send` or `sw:closePort` message arrives after the map WebSocket has closed and reset to null
- `websocket/cmd.php`: debug level 2 (default) now excludes `E_DEPRECATED` alongside `E_NOTICE` — suppresses constant Ratchet 0.4.3 dynamic property warnings on PHP 8.2 (`httpHeadersReceived`, `httpRequest`, `WebSocket`, `resourceId`, `remoteAddress` on `React\Socket\Connection`)

- `app/Controller/Controller.php` (`getEveServerStatus`): removed `getStatus` ESI call — always errored (404); ESI API panel now shows static OK/green
- `js/app/ui/dialog/map_settings.js`: new map tab now appears immediately after creation — PUT success handler injects map into `currentMapData` cache and calls `updateMapModule` when no tab exists yet
- `js/app/ui/dialog/map_settings.js`: map deletion now removes the tab immediately — DELETE success handler calls `deleteCurrentMapData` + `updateMapModule`
- `js/app/module_map.js`: fixed `updateMapModule` tab removal check — `Array.find` returns `undefined` (not `false`) for missing maps; `!== false` check was keeping deleted tabs; changed to truthiness check so both `undefined` and `false` trigger tab removal
- `js/app/setup.js`: fixed WebSocket health check showing "CONNECTION FAILED" after a successful connection — `onclose` always fires after `onmessage` and was unconditionally overwriting the status; added `connected` flag set on valid response, `onclose` now skips the failure update when already connected
- `app/Controller/Setup.php`: removed SMTP_* vars from `$environmentVars` — email logging was removed in Phase 2; entries were showing as blank/missing in Settings > Configuration
- `app/Controller/Setup.php`: added Docker environment detection (`/.dockerenv`); Server > Environment variables panel now shows a "Container environment detected" banner and marks all build tool checks as "not required" / green when running in a container
- Removed swiftmailer entirely: `Config::getSMTPConfig()`, `isValidSMTPConfig()`, `getNotificationMail()` removed from `Config.php`; `isMailSendEnabled()` / `getSMTPConfig()` removed from `MapModel`, `UserModel`; mail poke block removed from `SystemModel`; `sendDeleteMail()` / `afterEraseEvent` mail call removed from `UserModel`; `send_rally_mail_enabled` label removed from `Setup.php`; `swiftmailer/swiftmailer` removed from `composer-dev.json`; SMTP_* vars removed from `app/environment.ini`, `development/environment.development.ini`, `development/env_upgrade.sh`

---

### Phase 2 — PHP 8 Upgrade

#### pathfinder-containers

**Dockerfile (`pathfinder.Dockerfile`)**
- Build stage: `php:7.2.34-fpm-alpine3.12` → `php:8.2-fpm-alpine`
- Runtime stage: `trafex/alpine-nginx-php7` → `trafex/php-nginx:3.6.0` (PHP 8.3, pinned)
- Removed ZMQ extension (`zeromq-dev`, `pecl install zmq`) — not used anywhere in the codebase
- Removed `redis-5.3.7` version pin — unpinned `pecl install redis` works on PHP 8.2
- All PHP package references updated `php7-*` → `php83-*`
- Removed expired DST Root CA X3 workaround (no longer needed)
- Fixed `as` → `AS` in `FROM ... AS build` (Dockerfile best practice)
- Merged consecutive `RUN` layers in the runtime stage into one

**Static config**
- `static/supervisord.conf`: `php-fpm7 -F` → `php-fpm83 -F`
- `static/entrypoint.sh`: `/etc/php7/conf.d/` → `/etc/php83/conf.d/`
- `static/php/fpm-pool.conf`: Added `listen = 127.0.0.1:9000` — `trafex/php-nginx` defaults to a Unix socket but nginx expects TCP 9000

**Infrastructure**
- `compose.yml`, `compose.dev.yml`: Replaced abandoned `bianjp/mariadb-alpine:latest` (last updated 2019, exits immediately) with `mariadb:10.11` (official, LTS until 2028)
- `compose.yml`, `compose.dev.yml`: Replaced `redis:7-alpine` with `valkey/valkey:8-alpine` — Valkey is the Linux Foundation fork of Redis maintained after Redis 7.4's license change to RSALv2/SSPL; wire-compatible drop-in replacement; `redis-server` → `valkey-server`
- Added `compose.dev.yml`: standalone development compose file — no Traefik, `pf` exposed directly on port 80, uses local `build:` instead of registry image
- `compose.yml`: Fixed `depends_on` typo (`pfdb` → `pf-db`)
- `.env.example`: Updated `PATHFINDER_SOCKET_HOST` from `pathfinder-socket` → `pf-socket` to match service name
- `static/pathfinder/environment.ini`, `.env.example`: Removed SMTP configuration vars (email logging deprecated — see pathfinder changes below)

---

#### pathfinder (submodule) — v3-phase-2

**Dependencies (`composer.json`)**
- PHP constraint: `>=7.2` → `>=8.2`
- `bcosca/fatfree-core`: `3.7.*` → `3.8.*` — 3.7.x uses `$GLOBALS += [...]` which is fatal in PHP 8.2; 3.8.x fixes this
- `goryn-clade/pathfinder_esi`: `2.1.4` → `3.0.1`
- `cache/void-adapter`: `1.0.*` → `^1.1` — 1.0.x requires PHP ^5.6||^7.0
- `firebase/php-jwt`: kept at `^6`; added `config.audit.ignore` for advisory PKSA-y2cr-5h3j-g3ys (all v6.x affected, no v7 available)
- Removed `swiftmailer/swiftmailer` (abandoned; see email logging removal below)

**Email logging removed**
- `app/Lib/Logging/AbstractLog.php`: Removed `getHandlerParamsMail()` method and `case 'mail'` from `getHandlerParams()`
- `app/Lib/Monolog.php`: Removed `'mail'` entries from `FORMATTER` and `HANDLER` constants (`SwiftMailerHandler`, `MailFormatter`)

**PHP 8.2 compatibility — controllers**
- `app/Controller/AppController.php`: Initialize `tplCharacterId = null` in `beforeroute()` — only set by `MapController` when authenticated; undefined variable is fatal warning in PHP 8 when F3's error handler is active
- `app/Controller/AppController.php`: Initialize `SESSION.SSO.ERROR = null` in `beforeroute()` if not already set — accessing a null array offset (`$SESSION['SSO']['ERROR']`) is a warning in PHP 8
- `app/Controller/Controller.php`: In the error handler path (4xx/5xx), set safe defaults for `tplBodyClass`, `tplJsView`, `tplCharacterId` if not already defined — error paths skip `AppController::beforeroute()`

**PHP 8.2 compatibility — templates**
- `public/templates/view/login.html`: Added `<set registrationStatusButton="" />` and `<set registrationStatusTitle="" />` defaults before the conditional block — previously only set when registration was disabled, leaving variables undefined when enabled
- `public/templates/modules/lazy_image.html`: Added defaults for `size` (`@size ?? 160`), `srcWebp` (`""`), `src` (`@src ?? ""`), `alt` (`@alt ?? ""`) — these are only set inside conditional blocks; accessing undefined template variables compiles to undefined PHP variables which warn in PHP 8

**PHP 8.2 compatibility — static analysis (PHPStan level 8)**
- Added comprehensive `@property` PHPDoc declarations to `app/Model/AbstractModel.php` covering 39 common ORM properties (e.g., `$_id`, `$name`, `$typeId`, `$characterId`, `$mapId`, `$systemId`, etc.) — resolves ~576 of 642 "undefined property" PHPStan errors
- Fixed 147+ malformed `@var` PHPDoc comments across 50 files: corrected format from `@var $var Type` (invalid) to `@var Type $var` (valid)
- Added 23+ null checks across controllers to guard method calls on nullable model objects returned by factory methods (`getCharacter()`, `getUser()`, `getCorporation()`, `getAlliance()`, `getDB()`, etc.)
- Fixed 6 "Cannot call method" errors in `AbstractModel.php`: added null checks for `getTableModifier()` calls and DateTime validation
- Fixed 5 remaining "Cannot call method" errors in Model classes: CharacterModel, CronModel, UserModel, StructureModel with DateTime/model object null checks
- Changed `AbstractModel::getNew()` return type from `?self` to `self` — method always returns instance or throws exception, never null
- Added 101+ missing parameter type hints (10.4% of 970 total):
  - Phase 1: `AbstractModel` (17), `MapModel` (8+), `Route.php` (10+), `CharacterModel` (11), `SystemModel` (8), `ConnectionModel` (7), `SystemSignatureModel` (7), `AbstractWebhookHandler` (11), `CorporationModel` (7), `Util.php` (7)
  - Phase 2a: `TypeModel` (5), `AbstractUniverseModel` (6), `PriorityCacheStore` (3), `Controller` (4), `CharacterLogModel` (3), `SystemModel` (Universe, 4), `Config` (3), `Api/Rest/System` (3), `Api/Rest/Map` (3)
  - Phase 2b: `Api/Rest/Route` (7), `Pathfinder/SystemModel` (2), `ConnectionModel` (3 — setEndpointData generic type added)

**Remaining PHP 8 static analysis issues (PHPStan level 8)**
- 7 "Cannot call method on nullable" errors remaining (mostly edge cases in Rest/Log.php, Rest/Map.php, User.php where assignments in conditionals still register as nullable)
- ~869 "missing parameter type" errors remaining (101+ fixed in phase 1-2a-2b, mostly in vendor code and additional Model/Controller files)
- ~1,000 "Class not found" errors for Fat-Free Framework classes (`Base`, `Template`, `Log`, etc.) — would require stubs or F3 type definitions
- ~626 "missing return type" errors across Model/Controller methods
- ~729 "missing iterable value type" errors (array properties/parameters without generic type parameters)

---

#### pathfinder (submodule) — additional fixes

**PHP 8 compatibility — DB layer**
- `app/Lib/Db/Pool.php`: `pushError()` accessed `$this->errors[$alias]` before the key existed — changed to `!isset(...) || !is_array(...)` to avoid PHP 8 undefined array key warning

---

#### pathfinder_esi — v3.0.0 → v3.0.4

**Dependencies (`composer.json`)**
- PHP constraint: `>=7.1` → `>=8.2`
- `guzzlehttp/guzzle`: `^6.0` → `^7.0`
- `caseyamcl/guzzle_retry_middleware`: `^2.3` → `^2.9`
- `cache/void-adapter`: `1.0.*` → `^1.1`

**Guzzle 6 → 7 migration**
- `app/Lib/Middleware/GuzzleCacheMiddleware.php`:
  - `\GuzzleHttp\Psr7\parse_header()` → `\GuzzleHttp\Psr7\Header::parse()`
  - `\GuzzleHttp\Psr7\stream_for()` → `\GuzzleHttp\Psr7\Utils::streamFor()`
  - `\GuzzleHttp\Promise\inspect_all()` → `\GuzzleHttp\Promise\Utils::inspectAll()`
- `app/Lib/Middleware/Cache/CacheEntry.php`:
  - `\GuzzleHttp\Psr7\parse_header()` → `\GuzzleHttp\Psr7\Header::parse()` (2 occurrences)
  - `\GuzzleHttp\Psr7\stream_for()` → `\GuzzleHttp\Psr7\Utils::streamFor()`
- `app/Lib/Middleware/Cache/Strategy/PrivateCacheStrategy.php`:
  - `\GuzzleHttp\Psr7\parse_header()` → `\GuzzleHttp\Psr7\Header::parse()` (4 occurrences)
- `app/Lib/Stream/JsonStream.php`:
  - `\GuzzleHttp\json_decode()` → `\GuzzleHttp\Utils::jsonDecode()`
- `app/Lib/WebClient.php`:
  - `\GuzzleHttp\Psr7\stream_for(\GuzzleHttp\json_encode(...))` → `\GuzzleHttp\Psr7\Utils::streamFor(\GuzzleHttp\Utils::jsonEncode(...))`

**`caseyamcl/guzzle_retry_middleware` v2.13 breaking change**
- `app/Lib/Middleware/GuzzleRetryMiddleware.php`: `__construct()` was made `final` in v2.13; refactored to override `factory()` static method instead, injecting `on_retry_callback` at factory time; `retryCallback()` and `getLogMessage()` converted to static methods (`makeRetryCallback()`, `buildLogMessage()`)

**PSR-7 v2 return type incompatibility (v3.0.2 → v3.0.3)**
- `app/Lib/Stream/JsonStream.php`: `getContents()` returns decoded JSON (`mixed`), but PSR-7 v2 (shipped with Guzzle 7) declares `StreamInterface::getContents(): string` — PHP 8.3 treats this as a fatal incompatibility; added `#[\ReturnTypeWillChange]` to the class implementation
- `app/Lib/Stream/JsonStreamInterface.php`: **removed** the `getContents()` re-declaration entirely (v3.0.3) — `#[\ReturnTypeWillChange]` only suppresses the fatal on concrete class method implementations, not on interface method re-declarations; re-declaring `getContents()` without a return type in a child interface causes a PHP 8.3 fatal compile error regardless of the attribute; leaving the declaration absent lets `JsonStream::getContents()` satisfy PSR-7 v2 via the attribute alone

**PSR-7 v2 `getContents()` fatal — correct fix (v3.0.4)**
- `app/Lib/Stream/JsonStream.php`: `getContents()` override with `mixed` return is incompatible with `StreamInterface::getContents(): string` in PSR-7 v2; `#[\ReturnTypeWillChange]` only suppresses this for PHP's own built-in interfaces, not userland ones — replaced with two methods: `getContents(): string` (raw, PSR-7 compliant) and `decode(): mixed` (JSON-decoded result)
- `app/Lib/Stream/JsonStreamInterface.php`: added `decode(): mixed` declaration; removed explanatory comment from v3.0.3 that is now superseded
- `app/Lib/Middleware/GuzzleLogMiddleware.php`: updated `getErrorMessageFromResponseBody()` to call `->decode()` instead of `->getContents()` on `JsonStream`/`JsonStreamInterface` instances
- `app/Client/AbstractApi.php`: updated both `send()` and `sendBatch()` body content extraction to call `->decode()` when body `instanceof JsonStreamInterface`, otherwise `->getContents()`

**PHP 8 undefined array key warnings (v3.0.2)**
- `app/Lib/Middleware/GuzzleLogMiddleware.php`: `mergeOptions()` accessed `$options['log_on_status']` and `$options['log_off_status']` directly — added `?? []` null-coalescing to both

---

### Phase 3 — PHP 8.2 Static Analysis

#### pathfinder-containers

**Tooling**
- Added `squizlabs/php_codesniffer` + `phpcompatibility/php-compatibility` to Composer dev deps — purpose-built cross-version compat checker
- Added `.phpcs.xml` — PHPCompatibility ruleset targeting PHP 8.2, scanning `pathfinder/app` and `websocket/app`, excluding vendor/tmp; `phpcs` exits 0 (0 errors, 1 benign warning about a PHP 7.4 method signature change in phpcompatibility itself)
- Updated `rector.php` — activated `withPhpVersion(PHP_82)`, `withPhpSets(php82: true)` across both app paths; previously had all coverage levels at 0 / no target
- Added `phpstan-baseline.neon` (tracked) — 2481 pre-existing level-8 errors baselined to separate compat hits from debt; started at ~4015 before this phase's fixes
- Added `phpstan-bootstrap.php` (tracked, not active) — kept for reference; `scanFiles` approach replaced `bootstrapFiles` to avoid F3's AutoloadSourceLocator crash
- Added `PHP8_STATIC_ANALYSIS.md` — 7-phase execution runbook with STOP checkpoints and exact commands
- Updated `phpstan.neon` — wired in baseline, switched from `bootstrapFiles` to `scanFiles` for F3/Monolog/Ratchet vendor files (avoids react/promise `case x;` syntax causing F3 to throw a fatal via `set_error_handler`)

**Dockerfile fix**
- `pathfinder.Dockerfile`: Added post-composer `sed` to initialize `$fieldsCache = []` in f3-cortex's class declaration — `array_key_exists($key, null)` is TypeError in PHP 8 but returned false silently in PHP 7; fixes `/setup` 500 on `CronModel->getData()`

#### pathfinder (submodule)

**Rector PHP 8.2 rewrites (91 files, 406 insertions, 580 deletions)**
- String class name literals → `::class` constants in all ORM `fieldConf` relation arrays (`belongs-to-one`, `has-many`)
- Closures → arrow functions throughout Controllers and Lib/
- Switch → match expressions where branches fall through cleanly
- Constructor property promotion on value-object / non-ORM classes
- `$this->client::class` in `AbstractClient::__call()` (new class-on-expression syntax)

**Implicit nullable parameter fixes**
- `MapModel::save(?CharacterModel $characterModel = null)` — added `?` prefix
- `AbstractMapTrackingModel::save(?CharacterModel $characterModel = null)` — added `?` prefix
- `Config::inDownTimeRange(?\DateTime $dateCheck = null)` — added `?` prefix
- `AbstractLog::addHandler(string, ?string, ?\stdClass)` — added `?` prefix on optional params
- `LogInterface::addHandler(string, ?string, ?\stdClass)` — matching interface declaration

**PHP 8 compatibility fixes**
- `Config::parseSocketUrl()`: added `is_string($socketUrl)` guard before `parse_url()` calls
- `Setup::getSessionConfig()`: added `is_string($sessionSavePath)` guard before `parse_url()` call
- `Sso::getCcpJwkData()`: added missing `return []` in failure branch (PHPStan dead-code hit)
- `AbstractWebhookHandler`: removed dead `CURLOPT_SAFE_UPLOAD` block (constant removed in PHP 8.0)
- `ReverseSplFileObject`: added explicit return types on all 5 `Iterator` methods (`rewind(): void`, `current(): string`, `key(): int`, `next(): void`, `valid(): bool`) — PHP 8.1 `method.tentativeReturnType` rule

#### websocket (submodule)

- `composer.json`: `"php-64bit": ">=7.1"` → `">=8.2"`
- `Payload::jsonSerialize(): mixed` — added return type for PHP 8.1 `JsonSerializable` covariance
- Rector PHP 8.2 rewrites (5 files): constructor promotion on `Store`, `TcpSocket`; arrow functions in `MapUpdate`, `LogFileHandler`, `AbstractMessageComponent`

---

### Phase 4 — Runtime smoke-test fixes (PHP 8 / browser testing)

#### pathfinder-containers

**Dockerfile (`pathfinder.Dockerfile`)**
- Added `sed` patch for `pathfinder_esi/app/Client/Ccp/Sso/Sso.php`: `if(!$body->error)` → `if(!($body->error ?? null))` — `$body` is null on network error; PHP 8 E_WARNING on null property access is fatal via F3
- Added `sed` patch for `pathfinder_esi/app/Client/EveScout/EveScout.php`: `if(!$body->error)` → `if(!isset($body->error))` — EVE Scout API v2 returns a JSON array on success; PHP 8 rejects property access on arrays

**Static config**
- `static/php/php.ini`: Added `session.gc_maxlifetime = 86400` and `session.cookie_lifetime = 86400` — default 1440s (24 min) was expiring sessions, causing 403 on idle
- `static/pathfinder/environment.ini`: `DEBUG = 0` → `DEBUG = 3` — enables full stack traces in dev

**Dependencies**
- `pathfinder/composer.json`: Re-added explicit `"bcosca/fatfree-core": "3.9.*"` — was dropped during PHP 8 upgrade; 3.9.2 is already installed transitively but pinning prevents uncontrolled upgrades

#### pathfinder (submodule)

**PHP 8 compatibility — controllers**
- `app/Controller/AccessController.php`: Added `is_object($character)` guard in debug logging block — `$character` is null in "NO SESSION FOUND" path; accessing `->name` on null is fatal
- `app/Controller/Api/Map.php`: `$systemData['mapId']` → `$systemData['mapId'] ?? 0` (line 707); added `?? []` / `?? false` guards on all keys in `updateUserData` system data block
- `app/Controller/Api/Rest/Map.php`: `$compare['old']` / `$compare['new']` → `?? []` — `compareAccess()` returns only `['new' => ...]` when no existing records exist
- `app/Controller/Api/Rest/System.php`: `$requestData['isCcpId']` → `?? false` — optional GET param
- `app/Controller/Api/Statistic.php`: `$postData['period/typeId/year/week']` → `?? ''` / `?? 0` guards on all optional POST params
- `app/Controller/Api/Rest/AbstractEveScoutController.php`: Added null guard after `getSystemData()` — returns null when system not in universe DB; throws `RuntimeException` caught by existing try/catch

**PHP 8 compatibility — route search (`app/Controller/Api/Rest/Route.php`)**
- `filterData` keys `stargates/jumpbridges/wormholes/…/excludeTypes/endpointsBubble` — all optional; added `?? false/''/ []` guards
- `array_walk` callback `&$key` → `$key` — PHP 8 rejects by-reference key parameter
- `getRouteCacheKey()`: was passed string `$systemFrom`/`$systemTo` (names) where `int` expected; corrected to pass `$systemFromId`/`$systemToId`
- Cache key `implode`: `$keyParts` can contain `excludeTypes` array; replaced with `array_map(fn($v) => is_array($v) ? implode(',', $v) : (string)$v, $keyParts)`
- `$this->jumpArray[$systemId]` before key initialised → `$this->jumpArray[$systemId] ?? null` in `is_array()` check
- Thera jump data missing `regionId`/`constellationId`/`trueSec` fields: added `?? 0` / `?? 0.0` defaults in `updateJumpData()`
- `jumpNodes` key missing from dynamic jump data entry initialisation — added `'jumpNodes' => []`

**PHP 8 compatibility — models**
- `app/Model/Pathfinder/SystemModel.php`: `strtotime($this->rallyUpdated)` → ternary guard (field is nullable)
- `app/Model/Pathfinder/ConnectionModel.php`: `strtotime($this->eolUpdated)` → ternary guard (field is nullable)
- `app/Model/Pathfinder/MapModel.php`: `$config->slackWebHookURL` / `$config->slackChannel` → `?? null` guards — config object properties absent when webhook not configured

---

### Phase 1 — v3.0.0

### Infrastructure
- Added `docker-compose.override.yml` for local development: disables Traefik (assigned to `disabled` profile), exposes port 80 directly on localhost, builds `pf` from local Dockerfile instead of pulling image
- Fixed `docker-compose.yml`: `pf-redis` logging options was a string instead of a mapping; corrected to `max-size: "5m"` / `max-file: "3"`

### pathfinder-containers
- Bumped Composer `2.3.10` → `2.8.8` (PR #111)
- Locked `pecl install redis` to `redis-5.3.7` (last version supporting PHP 7.2) to fix build failure on modern PECL
- Fixed `pecl install zmq` — dropped deprecated `channel://pecl.php.net/` prefix
- Added `pecl channel-update pecl.php.net` before PECL installs to suppress protocol warning
- Changed `composer install` → `composer update --no-dev --optimize-autoloader` in `pathfinder.Dockerfile` to resolve dependencies from constraints rather than stale lock file

### pathfinder (submodule)
- Merged PR #206: Update links (pathfinder.ini, footer, splash, SSO templates)
- Merged PR #224: Wormhole data fix — added missing F216 (56543), J244 (73748), J377 (73749); corrected small hole duration from 16h to 4.5h; corrected X702 and F329 mass values
- Merged PR #242: Add specific wormhole class from visual identification (C1–C5 options)
- Merged PR #226: Fix Thera routes — EVE Scout API now returns array instead of object; also adds jump mass classification and EOL detection
- Merged PR #211: Bump `ip` `2.0.0` → `2.0.1` (security)
- Merged PR #196: Bump `async` `2.6.3` → `2.6.4`
- Merged PR #195: Bump `fast-xml-parser` and `is-svg`
- Merged PR #202: Bump `monolog/monolog` `2.3.5` → `2.9.2`
- Pinned `firebase/php-jwt` to `~6.3.0` (6.4+ requires PHP ≥7.4; was incorrectly bumped to 6.10.0)
- Kept `cache/redis-adapter` at `1.1.*` (1.2.0 requires PHP ≥7.4)
- Skipped PR #209 (thera route fix superseded by PR #226)
- Skipped PR #201 (cache/redis-adapter 1.2 requires PHP ≥7.4)
- Skipped PR #198 (firebase/php-jwt 6.10 requires PHP ≥7.4)
- Extracted shared EVE Scout logic into `AbstractEveScoutController`; `SystemThera` now extends it
- Added `SystemTurnur` controller — same EVE Scout API endpoint (`/v2/public/signatures`), filtered to Turnur (`30002086`) instead of Thera (`31000005`)
- Added `global_turnur.js` frontend module mirroring `global_thera.js`; registered in `module_map.js` at position 4
- Removed `node-sass` — incompatible with Node 22; `gulp-sass` was already configured to use Dart `sass` on line 19 of `gulpfile.js`, the `sass.compiler` override on line 45 was the only thing pulling it in
- Replaced `uglify-es` (abandoned) with `gulp-terser` for JS minification; Node 22 compatible
- Updated `engines.node` from `12.x` → `>=18` in `package.json`

### pathfinder_websocket (submodule)
- Merged PR #2: Increase JSON buffer size by 50% to prevent `Buffer size exceeded` errors on large maps (70–80+ systems)
