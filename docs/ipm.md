# Local IPM installation

The Basket Rescue archive contains the ObjectScript application, browser assets, synthetic inputs, bundled contest data and licenses. It requires Supply Chain Orchestrator and the `SC` namespace.

## Install the contest 1.4.0 package

Use the [v1.4.0 source checkout](https://github.com/boanerges1227/Basket-Rescue/tree/v1.4.0) so the installer, supporting weather service and acceptance tests match the archive. Docker Compose must support [`!override`](https://docs.docker.com/reference/compose-file/merge/#replace-value). This acceptance run used Compose 5.7.1. Choose a new project name and an unused loopback port.

```sh
export COMPOSE_PROJECT_NAME=brcontest-ipm-review
export BASKET_RESCUE_WEB_PORT=52961
curl -fL https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.4.0/basket-rescue-1.4.0.tgz -o basket-rescue-1.4.0.tgz
printf '%s  %s\n' 092faa396d9f5b830ac8580a75f2261dbb96dd77bb06eebfabc556a44df93475 basket-rescue-1.4.0.tgz | shasum -a 256 -c -
./install-ipm.sh ./basket-rescue-1.4.0.tgz
python3 tests/ipm-sample.py
./tests/supplier.sh
```

Expect `BR_IPM_DEMO_OK`, two `PASS` lines from the sample check, and `BR_SUPPLIER_OK`. Open `http://127.0.0.1:52961/basket-rescue/`. The IPM Compose override gives SCO only its durable data volume, with no host application-source mount. The package supplies its classes, web assets and sample inputs.

On December 17, 2026, these commands passed against the public archive in newly created volumes on ARM64 SCO CE 2026.1-1.7.3 / IRIS 2026.1 build 234U. [Evidence and version selection](contest-evidence.md)

Stop this review instance while preserving its data when finished.

```sh
docker compose -f compose.yaml -f compose.ipm.yaml stop
```

The API explorer and Tableau export were added on main after v1.4.0. Use the current source instructions in the [review guide](contest-review.md) to examine those features. The video identifies its separate v1.5.0 preview version.

## Install the historical 1.3.0 package

From the matching checkout run `./install-ipm.sh /path/to/basket-rescue-1.3.0.tgz`, or omit the filename to build locally. Use `COMPOSE_PROJECT_NAME` and `BASKET_RESCUE_WEB_PORT` to select a dedicated project and free loopback port. The root URL now opens the rescue command center. Each order URL contains the selected order ID. The archive includes the browser assets, training-independent forecast replay, case history and ETA observation classes. [1.3 acceptance](acceptance-1.3.md)

### Bilingual warehouse dashboard

The current checkout includes English and Simplified Chinese workspace assets and native warehouse dashboards. Use the language buttons in the workspace header or the language control on the first native BI widget. Each dashboard opens its own localized lot listing and links back to the workspace in the selected language. The SCO login and portal toolbar follow the platform configuration.

On an existing installation, compile the updated cube and library classes, then rebuild `BasketRescueWarehouse`, `BasketRescueSupplier` and `BasketRescueHumidity`. The standard sample installer builds these cubes. For BI users with explicit SQL permissions, the Chinese lot listing uses the same inventory and cube reads as the English listing, plus execute access to the read-only function `BasketRescue.BILabels_Chinese`. Both listings call `BasketRescue.CrunchCoLots_ShippingReason`.

## Install the historical 1.2.0 release

From the matching 1.2.0 source directory, run the following. The source distribution includes the weather adapter used by the Compose project. SCO loads its classes, official data and web assets from the IPM archive.

```sh
export COMPOSE_PROJECT_NAME=basket-rescue-ipm-120
export BASKET_RESCUE_WEB_PORT=52903
./install-ipm.sh dist/release-v1.2.0/basket-rescue-1.2.0.tgz
./tests/warehouse.sh
./tests/supplier.sh
# Use a disposable acceptance volume: this test changes replay thresholds, issues and duty history.
./tests/humidity.sh
```

If the archive is next to the extracted source directory, pass its actual path as the argument. Open the [local warehouse overview](http://127.0.0.1:52903/basket-rescue/#/warehouse). Physical warehouse sensor credentials are optional for the replay. The offline IPM bootstrap and separate x86-64 instructions follow below.

## Run the historical 1.1.0 package

Use the matching [1.1.0 checkout](https://github.com/boanerges1227/Basket-Rescue/tree/00c9b635ebc351301aeec90b1748b1bdc3b9c479) for these historical commands and tests. Build with `python3 package-ipm.py basket-rescue-1.1.0.tgz` or pass the retained local archive. The first bootstrap downloads the official IPM release and verifies its SHA-256. Each new Compose project has independent named volumes. [Docker Compose override syntax](https://docs.docker.com/reference/compose-file/merge/#replace-value)

```sh
export COMPOSE_PROJECT_NAME=basket-rescue-ipm-110
export BASKET_RESCUE_WEB_PORT=52903
./install-ipm.sh basket-rescue-1.1.0.tgz
```

Open [the dispatch workspace](http://127.0.0.1:52903/basket-rescue/). The release sample starts with two open shortage alerts, `BR-DEMO-001` and `BR-LOT-001`, and a saved shared-stock allocation event. To choose a different project or available loopback port, set the two environment variables above before running the script. To build the package from the current checkout and install that build, run `./install-ipm.sh` without an archive argument.

SCO CE 1.7.3 records IPM 0.10.7 metadata. The script downloads that exact release if the IPM CLI needs installation, then enables IPM in `SC`. For an offline bootstrap, set `BASKET_IPM_BOOTSTRAP` to the local path of `zpm-0.10.7.xml`. The expected SHA-256 is `e04fbd077e179a39d55518292e949f95359d64f298467a559c105f9e07fa45af`. [Official IPM release](https://github.com/intersystems/ipm/releases/tag/v0.10.7)

## Run on x86-64

On an x86-64 Docker engine this selects the native Linux x86-64 binaries. An ARM64 Docker engine needs working x86-64 emulation. This selects both the SCO and gateway manifests from the official registry and binds the gateway to loopback.

```sh
export COMPOSE_PROJECT_NAME=basket120-amd64
export BASKET_RESCUE_WEB_PORT=52904
export BASKET_IPM_PLATFORM=linux/amd64
./install-ipm.sh basket-rescue-1.2.0.tgz
docker compose -f compose.yaml -f compose.ipm.yaml -f compose.ipm-amd64.yaml exec -T sco uname -m
python3 tests/ipm-sample.py
python3 tests/web-lots.py
docker compose -f compose.yaml -f compose.ipm.yaml -f compose.ipm-amd64.yaml stop
```

The last command keeps the named data volumes. Use a fresh shell or unset `BASKET_IPM_PLATFORM` before running the native example. To use the dedicated native acceptance port, set `COMPOSE_PROJECT_NAME=basket120-arm64` and `BASKET_RESCUE_WEB_PORT=52903`.

## Install on an existing SCO instance

Copy the archive to a path readable by IRIS, such as `/tmp/basket-rescue-1.2.0.tgz`. In an administrative terminal with IPM enabled in `SC`, run the following. The installer creates the read-only web application and its viewer role. `LoadSample()` imports the fixtures, builds the shortage cube, seeds transferable stock and records the demo allocation event.

```objectscript
zn "SC"
zpm "load /tmp/basket-rescue-1.2.0.tgz"
do ##class(BasketRescue.Install).LoadSample()
zpm "list"
```

For 1.2.0 on an existing SCO instance, run the included `weather/server.py` as the weather service reachable from SCO at `weather:8080`; the Compose quick start configures this automatically. [Humidity integration](humidity.md)

Route `/basket-rescue/` to the instance through its Web Gateway. The local Compose project includes this gateway configuration. The web application serves the assets from the instance's durable data directory. The operator launcher in the source checkout can use the installed Compose project when the same two environment variables are set.

## Build the archive

```sh
python3 package-ipm.py
# Or pass an explicit archive location
python3 package-ipm.py /tmp/basket-rescue-local.tgz
```

The builder maps each `src/*.cls` file into `ipm/cls/BasketRescue/` in the archive and copies the full fixture and asset directories. The default output name comes from `module.xml`. File order, ownership and timestamps are normalized so reviewers can reproduce the SHA-256 from identical inputs.

## Release 1.1.0 verification

The frozen 1.1.0 archive is 48,038 bytes. Its SHA-256 is `8b62000c9cc3ddf01e743069ee91a9c60cd7f393b8737592f64190f6703ea7e8`. Two builds of the checkout produced identical bytes. All 30 archived files were compared with the frozen inputs, including 18 classes, the product catalog and the browser assets.

On November 30, 2026, a local AArch64 Docker engine (29.9.3, Compose 5.7.1) installed the same archive in two independent SCO databases. Both passed IPM load, sample initialization, `tests/ipm-sample.py` and `tests/web-lots.py`. `zpm "list"` in each `SC` namespace showed Basket Rescue 1.1.0 and SCO 1.7.3-202610011325. Each SCO container mounted only its named `/external` volume.

| Execution | Project and loopback port | Runtime observation |
| --- | --- | --- |
| Native ARM64 IPM | `basket110-arm64`, 52903 | Container architecture `aarch64`. IRIS for ARM64 Containers 2026.1 build 234U. |
| Emulated x86-64 IPM | `basket110-amd64`, 52904 | Both SCO and the gateway reported `x86_64`. IRIS for x86-64 Containers 2026.1 build 234U. |

The x86-64 measurements describe Docker emulation on the ARM host. The [platform override](../compose.ipm-amd64.yaml) pins the official `linux/amd64` manifests for SCO CE `2026.1-1.7.3` and Web Gateway `2026.1`.

| Fresh package evidence | Observed value |
| --- | --- |
| Browser assets | HTML, JavaScript and CSS matched the checkout byte for byte. |
| Native shortages | `BR-DEMO-001` and `BR-LOT-001` open. Zero execution receipts. |
| `BR-LOT-001` at packing time | 713 on hand, 233 eligible, 480 excluded, 273 required and a shortfall of 40. |
| Delayed shared-stock scenario | Waiting delivered 1 whole order. A transfer delivered 2. The event was recorded. |
| Official lookup for `PART004` | 16 catalog items, 5 earlier lots skipped, last skipped lot 70 Each at the shelf-life cutoff, first eligible lot 93 Each. |

### Reproduce the x86-64 source checkout test

A third independent database used the x86-64 SCO and gateway images with the repository's ordinary source, fixture and test mounts. `./start.sh` and `./tests/smoke.sh` passed, including shared allocation, the 21-day cutoff, transfer confirmation, shelf-life stock consumption and shipment replay. The asset and HTTP checks also passed after refreshing the browser files with `./web.sh`.

After stopping the IPM service on 52904, run in a fresh shell from the repository root. Compose uses the source checkout for this procedure.

```sh
export COMPOSE_PROJECT_NAME=basket110-amd64-source
export BASKET_RESCUE_WEB_PORT=52904
export COMPOSE_FILE=compose.yaml:compose.ipm-amd64.yaml
./start.sh
./tests/smoke.sh
python3 tests/ipm-sample.py
python3 tests/web-lots.py
docker compose stop
```

## Previous release verified on November 28, 2026

The local 1.0.0 archive has SHA-256 `6ea82f80676ef98a5b579e357b29e201637f2a4633b24c8e869c6a7b8940f2d0`.

Docker Engine 29.9.3 and Compose 5.7.1 ran the ARM64 SCO CE `2026.1-1.7.3` image with a separate database. IRIS reported 2026.1 build 234U. IPM 0.10.7 listed `basket-rescue` 1.0.0 and `isc-supply-chain` 1.7.3-202610011325 in `SC`. The only mount on the SCO container was the named `/external` volume. All three browser assets matched the checkout byte for byte.

| Anonymous GET | Observed result |
| --- | --- |
| `/basket-rescue/data` | `BR-DEMO-001` open with 40 missing. Donor stock 60 on hand and 20 reserved. Zero receipts. |
| `/basket-rescue/allocation` | Saved event `BR-SUPPLIER-DELAY-001`. Waiting delivers 1 whole order and transferring delivers 2. |
| `/basket-rescue/lots/next?item=PART001` | 10 Each at `LOC-WARE-001`, lot `179458b8-4e8d-4c9a-9d5d-e45fe68c8012`, expiring January 14, 2028. |

To stop the isolated project and retain its data, run `docker compose -f compose.yaml -f compose.ipm.yaml stop` with the same environment variables.
