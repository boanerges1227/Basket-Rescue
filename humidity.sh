#!/bin/sh
# Manage weather observations, shifts and storage bays through IRIS. Pass user input as environment variables.
set -eu
cd "$(dirname "$0")"
usage() {
    cat >&2 <<'HELP'
./humidity.sh report [replay|live]
./humidity.sh station                        Relay current official NOAA data over host HTTPS
./humidity.sh poll STEP|live                 STEP: 0..99999, missing, stale, error
./humidity.sh duty ISSUE ack|handoff|confirmed|false-alarm OPERATOR [NOTE_OR_NEW_OWNER] [replay|live]
./humidity.sh thresholds OPEN_RH CLOSE_RH [replay|live]
./humidity.sh indoor BAY UTC_EPOCH_HOUR RH INSTRUMENT [live|replay]
./humidity.sh calibrate BAY OPEN_RH CLOSE_RH OPERATOR REASON [live|replay]
HELP
    exit 2
}
case "${1:-}" in
    station)
        [ "$#" -eq 1 ] || usage
        curl -fsSL --max-time 15 -A 'BasketRescue-Humidity/1' 'https://api.weather.gov/stations/KMDT/observations?limit=36' |
            docker compose exec -T weather python3 -B /weather/server.py --cache-station
        set -- poll live
        ;;
    report) [ "$#" -le 2 ] || usage ;;
    poll) [ "$#" -eq 2 ] || usage ;;
    duty) [ "$#" -ge 4 ] && [ "$#" -le 6 ] || usage ;;
    thresholds) [ "$#" -ge 3 ] && [ "$#" -le 4 ] || usage ;;
    indoor) [ "$#" -ge 5 ] && [ "$#" -le 6 ] || usage ;;
    calibrate) [ "$#" -ge 6 ] && [ "$#" -le 7 ] || usage ;;
    *) usage ;;
esac
docker compose exec -T -e "BR_W_OP=$1" -e "BR_W_A=${2:-}" -e "BR_W_B=${3:-}" -e "BR_W_C=${4:-}" -e "BR_W_D=${5:-}" -e "BR_W_E=${6:-}" -e "BR_W_F=${7:-}" sco iris session IRIS -U SC <<'COS'
 try { set op=$system.Util.GetEnviron("BR_W_OP"),a=$system.Util.GetEnviron("BR_W_A"),b=$system.Util.GetEnviron("BR_W_B"),c=$system.Util.GetEnviron("BR_W_C"),d=$system.Util.GetEnviron("BR_W_D"),e=$system.Util.GetEnviron("BR_W_E"),f=$system.Util.GetEnviron("BR_W_F") if op="report" { set r=##class(BasketRescue.Humidity).Report($select(a="":"replay",1:a)) } elseif op="poll" { set r=##class(BasketRescue.Humidity).Poll(a) } elseif op="duty" { set r=##class(BasketRescue.Humidity).Duty(a,b,c,d,$select(e="":"replay",1:e)) } elseif op="thresholds" { set mode=$select(c="":"replay",1:c) do ##class(BasketRescue.Humidity).Configure(a,b,mode) set r=##class(BasketRescue.Humidity).Report(mode) } elseif op="indoor" { set mode=$select(e="":"live",1:e) do ##class(BasketRescue.HumidityBay).Record(a,b,c,d,mode) set r=##class(BasketRescue.Humidity).Report(mode) } else { set mode=$select(f="":"live",1:f) do ##class(BasketRescue.HumidityBay).Configure(a,b,c,d,e,mode) set r=##class(BasketRescue.Humidity).Report(mode) } write !,r.%ToJSON(),! } catch err { write !,err.DisplayString(),! zhalt 1 }
 halt
COS
