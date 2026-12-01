# Basket Rescue

**TL;DR** · Pick the earliest shippable CrunchCo lot and see which orders shelf life puts at risk. Basket Rescue uses native SCO inventory to explain skipped lots. A linked demo order turns a 40-unit shortfall into a transfer, first-expiring-first-out assembly and a traceable sales shipment.

## What a reviewer can try

- Open the homepage and select Gingerbread Cookies. Inspect the 70-unit lot rejected at the 21-day boundary and the 93-unit lot recommended for picking. In the linked BR-LOT-001 example, 713 on hand yields only 233 eligible units. Transfer 40, pack 273 baskets and inspect the actual lot debits on the receipt.
- Open the shared-stock replay and switch from the original supplier arrival to the delayed one. Compare fulfilled orders and freight, then expand an order to see which components it received.
- Open a shortage for a 100-basket order. A 25-box transfer only covers 85 baskets. A timely 40-box transfer covers the entire order for CNY 80. A late truck misses assembly.
- Start the local operator session and calculate a live quote. Confirm, ship the transfer, sign at A, assemble, and dispatch. The native SCO issue closes after receipt. The final record holds the SCO sales shipment ID.

## Getting started

Run `./start.sh` from the source directory using Docker with Compose. Open the local gateway printed by the script. The English and Chinese READMEs describe inventory initialization, event replay, IPM and the order-scoped operator session. The source distribution includes an English demo video and screenshots.

**Stack:** InterSystems SCO CE 2026.1-1.7.3, ObjectScript, IRIS SQL, REST, native JavaScript and a local Python operator session. **License:** MIT for Basket Rescue; retained third-party notices accompany the gateway configuration and official dataset.

## Bonus Table

| Candidate item | Evidence in this distribution |
|---|---|
| Custom dataset | [Generated scenario and SCO field mapping](data-map.md) |
| Docker | [Compose quick start](../README.md) |
| IPM | [IPM installation and verification](ipm.md) |
| Demo video | [Shelf-life and fulfillment walkthrough](https://github.com/boanerges1227/Basket-Rescue/releases) |
