# ble-lab

> Pick what shows up in a Bluetooth list. Your Mac puts it on the air, fast.

Run it with no arguments, type a name, press Enter — it is on the air and
re-sent continuously from that moment:

```
$ ./ble-lab

ble-lab — type a name, press Enter, it goes on air.
  /help for commands, /quit to stop

name> Living Room TV
  re-sending every 0.05s (20/s) — faster than the radio can transmit; extra
  sends are wasted, not harmful
  on air: Living Room TV

name> /loop iPhone,Galaxy S24
  looping 2 name(s)
  on air: iPhone [tagged]
```

Type another name at any point and it replaces the one on air. Commands:

| Command | What it does |
|---|---|
| `<name>` | put that name on air now, replacing whatever is there |
| `/fast [n]` | re-send every n seconds (default 0.05) |
| `/hold` | stop re-sending, leave the name up |
| `/loop a,b,c` | cycle a list of names |
| `/names` | what is on air, and how many sends |
| `/list` | scan nearby for 5 s |
| `/catalog` | the built-in names |
| `/quit` | stop |

## Or skip the session

```sh
./ble-lab --name "iPhone"                      # one name, held
./ble-lab --name "AirPods Pro" --name "Bose QC45"   # a list you wrote
./ble-lab --count 20 --dwell 0.4               # LabNode-1 … LabNode-20, then holds the last
./ble-lab --count 20 --loop --dwell 0.4        # or cycle the generated names until Ctrl-C
./ble-lab --pick beacon                        # choose from a category, then run
./ble-lab --list                               # what is nearby right now
./ble-lab --catalog                            # every built-in name
```

## How fast is it, really

Measured on macOS 27.2.1 with an Apple N1 controller, not estimated:

| Question | Answer |
|---|---|
| Time for one rename (API round trip) | **25 renames in 2 ms** — effectively instant |
| Time for a name to reach the air | ~100 ms; the radio's advertising interval is longer than the API |
| Session re-send rate | **0.05 s (20/s)** — as fast as is useful; extra sends are wasted, not harmful |
| Default dwell when cycling a list | **0.4 s** — above the airtime floor, so every name is transmitted |
| Identities per minute at 0.4 s | 150 |
| Two identities at once | **No.** One peripheral per process; a second replaces the first |

That last row is the honest limit. A Mac cannot put several devices on the air
simultaneously — CoreBluetooth has no API for it. What it can do is change
identity faster than a person can read the list, which is what "many devices
appear" looks like to a scanner.

`--dwell` below 0.1 s renames faster than the radio transmits, so some names
never leave the Mac. The tool says so when you do it:

```
$ ./ble-lab --name X --dwell 0.05
  faster than the controller can use; it will rename faster than the radio
  transmits, so most names never reach a scanner
```

## What a scanner actually sees

A legacy BLE advertisement holds **31 bytes**. This tool fills them in a fixed
order and tells you what happened:

| Field | Bytes |
|---|---|
| flags | 3 |
| local name | 2 + its length |
| the tag UUID | 18 |

So **8 bytes of name** fit beside the tag, and **26 bytes** fit alone. The tool
decides rather than truncating silently:

| Name length | What is sent |
|---|---|
| ≤ 8 bytes | name + tag, all inside 31 bytes |
| 9–26 bytes | name whole, **tag dropped** |
| > 26 bytes | name cut to 26, and the report says it was cut |

A name a scanner can see beats a tag it cannot, so the tag goes first.

## The tag

Names that have room carry the 128-bit service UUID

```
8EC90001-F315-4F60-9FB8-838830DAEA50
```

so you can prove from another machine that a device is this tool and not a
random phone nearby. `--list` prints `[ble-lab]` next to anything carrying it.

## Install

Needs the Xcode command line tools (`xcode-select --install`) and nothing else.
No dependencies, no `sudo`, no config files.

```sh
git clone https://github.com/jackbobddddd-eng/ble-lab.git
cd ble-lab
swift build -c release
./.build/release/ble-lab
```

## The built-in names

40 names across ten categories, each with a note on what it pretends to be:

```
./ble-lab --catalog
```

| Category | Examples |
|---|---|
| audio | AirPods Pro, AirPods Max, Bose QC45, JBL Flip 6, Sony WH-1000XM5 |
| phone | iPhone, Galaxy S24, Pixel 8, Nothing Phone |
| computer | MacBook Pro, ThinkPad X1, Surface Pro, Dell XPS 13 |
| wearable | Apple Watch, Garmin Fenix, Fitbit Charge, Whoop 4.0 |
| peripheral | MX Master 3, Magic Keyboard, Keychron K2 |
| home | Philips Hue, Nest Thermostat, August Lock, Roomba |
| tv | Chromecast, Apple TV, Roku Streambar, Fire TV Stick |
| car | Tesla Model 3, BMW i4, CarPlay |
| beacon | Tile Mate, AirTag, Chipolo ONE |
| fun | Flipper Zero, Skynet, Not A Real Device |

Every one of these fits a legacy packet — the test suite asserts it, so the
catalog cannot quietly contain a name that would be cut.

## Options

```
--name <name>        a name to advertise; repeat for several (skips the session)
--count N            generate N names (LabNode-1 … LabNode-N)
--prefix <text>      prefix for generated names (default LabNode)
--pick <category>    start the prompt at a category
--catalog            print every built-in name and exit
--dwell <seconds>    how long each name stays on air (default 0.4, min 0.01)
--seconds <seconds>  stop after this long; default is until Ctrl-C
--loop               cycle after the last name; timed runs cycle by default
--no-loop            hold the last name instead of starting again
--list               scan for nearby devices and exit
--scan-seconds N     how long --list scans (default 10)
--plain              no live status line; one line per name
--json               one JSON object per event
--quiet              only errors
--no-color           no ANSI colour
```

## Seeing it from another device

- **iPhone / Android:** nRF Connect or LightBlue, scan, look for the name and
  the `8EC90001-…` service UUID.
- **Another Mac:** `./ble-lab --list`.

This Mac cannot see its own advertisements — its own controller does not report
its own packets when scanning — so proving it is on the air needs a second
device.

## Permission

macOS asks once whether your terminal may use Bluetooth. If you answered no:

**System Settings → Privacy & Security → Bluetooth** → enable your terminal.

## What this tool deliberately does not do

The test suite asserts every one of these, so a later edit cannot quietly add
them:

- **No connecting** to any peripheral
- **No pairing or bonding**
- **No reading or writing characteristics**
- **No service discovery** on anyone else's device
- **No shelling out** to `blueutil`, `hcitool` or anything else
- **No network access**
- **No `sudo`, no setuid**

It advertises, and it scans. It cannot touch another device and cannot knock one
off the air.

## Test

```sh
bash tests/run.sh
```

Five suites, 46 checks:

| Suite | What it covers |
|---|---|
| `test-session.sh` | typing a name puts it on air; every command in the session |
| `test-packet.sh` | the 8 / 9 / 26 / 27-byte boundaries |
| `test-cli.sh` | exit codes, every catalog category, every preset fits a packet |
| `test-timing.sh` | how many identities actually go on air per second at a given dwell |
| `test-safety.sh` | no connect, pair, read, write, discover, shell out or network |

## Test only your own hardware

Broadcasting a BLE identity is not itself an attack, but a stream of fake
devices in a shared space is interference with other people's devices. Run it at
home, on your own gear. Not in an office, a café, a hotel or a conference.

## Licence

MIT.
