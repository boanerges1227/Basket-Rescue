# Harrisburg warehouse humidity

Warehouse managers can follow an outdoor humidity warning for CrunchCo Distribution Center (`LOC-WARE-001`, Harrisburg, PA) from the warehouse dashboard to a native SCO Issue. The default review uses synthetic hourly outdoor readings over HTTP. The live channel uses observations from the nearby Harrisburg International Airport station, KMDT. Indoor measurements carry their own instrument, storage bay and observation hour. [Official contest locations](https://github.com/isc-chlangle/sc-developer-contest-setup/blob/90f15b90705043aab2cd79092db925acc3604a62/dataset/locations.csv)

## Replay and inspect an Issue

After sample initialization, run `./humidity.sh report`. The seeded event starts at 09:00 UTC on December 11. The 10:00 reading of 81% confirms it. Open the report’s `nativeIssuePath` in the same Gateway using a SCO account with Issue read access. The standard `SC_SC_API_RO` role can retrieve the native JSON at that link. Anonymous requests require authentication.

| Step | Scenario time, UTC | Outdoor RH | Outcome |
| --- | --- | --- | --- |
| 0 | 08:00 | 63% | Normal |
| 1 | 09:00 | 75% | First high hour |
| 2 | 10:00 | 81% | Issue opened |
| 3 | 11:00 | 84% | Same Issue stays open |
| 4 | 12:00 | 69% | Recovery pending |
| 5 | 13:00 | 65% | Issue closed, episode retained |

Run `./humidity.sh poll 3` to advance. Repeating a step preserves its count. The six-value sequence repeats at later hours, so steps 6 through 11 create a separate episode. Use `./humidity.sh poll missing`, `stale` or `error` to see a data-quality state alongside the last accepted reading. Two consecutive hours at or above 75% RH open an alert. Two consecutive hours below 70% RH close it. A gap breaks the pending streak. To change the demonstration thresholds for subsequent readings, run `./humidity.sh thresholds 80 72 replay`.

`Basket Rescue Weather` runs inside the SCO interoperability production and requests JSON from the Compose service `weather:8080`. The native `BasketRescueHumidity` cube evaluates the affected Location and the issue-enabled Business KPI updates its Issue. SCO 1.7.3 counts a previously closed KPI-and-location match as existing. On recurrence, Basket Rescue checks the positive KPI result, confirms there is no open Issue and records the next episode via the SCO Data API. Each event keeps its own UID and recovery history. [SCO Issue API](https://docs.intersystems.com/supplychain20261/csp/docbook/DocBook.UI.Page.cls?KEY=SCAPI_issue)

## Live station data

Run `./humidity.sh poll live` for a direct request using the weather container’s HTTPS connection. The adapter selects the last quality-checked reading in the latest completed UTC hour available and retains the station’s observation timestamp. Readings more than two hours old have a stale status. A missing upstream RH value or transport failure leaves the confirmed state in place. Live and replay use independent rules, KPIs and incident histories. [NWS weather observations API](https://www.weather.gov/documentation/services-web-api)

When the host can reach NOAA and container HTTPS is unavailable, `./humidity.sh station` fetches the official station response using host HTTPS, relays it to the weather service and triggers a SCO HTTP poll. The service validates the station ID and units and keeps this relay cache for five minutes. `transport` identifies the path. Standard curl proxy settings apply to the host. Set `BASKET_WEATHER_HTTPS_PROXY` to configure HTTPS for the container.

For automatic polling, set `BASKET_WEATHER_LIVE=1` before starting Compose and initializing the sample. This registers the separate `Basket Rescue Live Weather` business service with the standard `Ens.InboundAdapter` and a 900-second call interval. Use `./humidity.sh report live` to read its most recent status.

## Duty and storage bays

Use the current Issue UID from the report. The operator session records the supplied duty name, handoff recipient, UTC time and inspection result. The example names below represent two shifts.

```sh
./humidity.sh duty "$ISSUE" ack Alex
./humidity.sh duty "$ISSUE" handoff Alex Pat
./humidity.sh duty "$ISSUE" confirmed Pat "Packing bay inspected"
```

Use `false-alarm` for an inspected false positive and append `live` after the note when handling a live Issue. `falseAlarmRatePct` divides false positives by episodes with a recorded verdict. `meanAckSeconds` uses wall-clock time from Issue recognition to first acknowledgement, across acknowledged episodes only. The report includes both denominators. Values appear once a corresponding observation exists.

Use `./humidity.sh indoor BAY UTC_EPOCH_HOUR RH INSTRUMENT live` to enter an actual hourly reading from an instrument. Use the integer UNIX timestamp for the start of the hour. The latest reading per bay shows instrument identity, time, RH, and its difference in percentage points from a matched outdoor hour. `./humidity.sh calibrate BAY OPEN_RH CLOSE_RH OPERATOR REASON live` records site-specific thresholds and the operator’s basis for calibration. The first qualifying indoor reading raises the local bay indicator, and a reading below the recovery threshold clears it. The outdoor KPI continues to require two consecutive hours.

The package ships without physical indoor measurements. The automated acceptance test creates one explicitly labeled QA meter record in the replay channel. Run `python3 -B tests/weather.py` for the provider contract or `./tests/humidity.sh` on a disposable source or IPM Compose installation for the full native lifecycle. The latter advances the replay through recovery and leaves a new open Issue for review.
