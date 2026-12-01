# ble-lab

> Advertise Bluetooth LE identities from a Mac, with a name you choose, for
> testing in your own home.

A small Swift command-line tool. It puts this Mac on the air as a Bluetooth LE
peripheral and tells you exactly what the controller accepted — including the
cases where it cannot do what you asked.

```
$ ./ble-lab --name "Lab-1" --seconds 5
advertising: Lab-1  [tagged]
stopped

$ ./ble-lab --count 4 --prefix LabNode --interval 1.5
advertising: LabNode-1  [tagged]
advertising: LabNode-2  [tagged]
advertising: LabNode-3  [tagged]
advertising: LabNode-4  [tagged]
stopped
```

## Read this first: one at a time, not many at once

You asked for as many Bluetooth devices on the air as you want, at once. **A Mac
cannot do that**, and no amount of code changes it:

- CoreBluetooth advertises **one peripheral per process**. Starting a second
  advertisement replaces the first; there is no API for two.
- Each process is one peripheral, so you could start several processes — but
  they contend for the same controller, and in testing the second one does not
  reliably get on the air.

What the hardware *does* allow, and what this tool does, is **many identities
over time**: one on the air at a time, renamed or replaced every interval. A
scanner watching the room sees device after device appear. Measured on this
machine, a rename takes **50–260 ms**, so you can cycle a long list quickly.

If you need genuinely simultaneous devices, that is a job for several cheap USB
BLE dongles or a couple of Raspberry Pis, one peripheral each. The honest
summary: *one at a time from a Mac, many over time, many at once only with more
radios.*

## What was measured

Run on macOS 27.2.1 with an Apple N1 Bluetooth controller, because the numbers
matter more than the marketing:

| Question | Answer |
|---|---|
| Does a Mac advertise as an LE peripheral? | Yes, `CBPeripheralManager` works |
| Two advertisements at once? | No — the second replaces the first |
| Time to change the advertised name | 50–260 ms (`stopAdvertising` + `startAdvertising`) |
| Does it accept a 60-byte name? | Yes, without error |
| Will a scanner see a 60-byte name? | No — a legacy packet holds 31 bytes total |
| Can the Mac see its own advertisement? | No. This Mac's own controller does not report its own packets when scanning |
| Can it see other devices? | Yes, `--list` found 20+ nearby devices |

The last two are why the tool does not claim to verify itself: proving the
packet is on the air needs a second device, a phone with nRF Connect, or another
Mac running `--list`.

## What goes in the packet, and why it sometimes does not fit

A legacy BLE advertisement holds **31 bytes**. This tool puts in:

- flags — 3 bytes, always
- the local name — 2 bytes of header plus its UTF-8 length
- the tag UUID — 18 bytes (a 128-bit service UUID)

That leaves **8 bytes** for a name if you want the tag too, and **26 bytes** if
you do not. Rather than silently truncating, the tool decides and says so:

| Name length | What is sent |
|---|---|
| ≤ 8 bytes | name + tag, all inside 31 bytes |
| 9–26 bytes | name whole, **tag dropped** |
| > 26 bytes | name cut to 26 bytes, and the report says it was cut |

A name a scanner can see beats a tag it cannot, so the tag is the field that
goes first. The `--json` output carries `requested_name`, `name`, `packet_bytes`,
`name_fits` and `tag` so a script can see exactly which happened.

## The tag

Every advertisement that has room carries the 128-bit service UUID

```
8EC90001-F315-4F60-9FB8-838830DAEA50
```

so you can prove from another machine that a device is this tool and not a
random phone nearby. On the scanning side, `--list` prints `[ble-lab]` next to
any device carrying it.

## Install

Needs the Xcode command line tools (`xcode-select --install`) and nothing else.

```sh
git clone https://github.com/jackbobddddd-eng/ble-lab.git
cd ble-lab
swift build -c release
./.build/release/ble-lab --name "Lab-1" --seconds 10
```

## Usage

```
ble-lab --name <name> [--seconds N]      one identity
ble-lab --name a --name b --interval 3   rotate through names
ble-lab --count 10 [--prefix LabNode]    generate 10 names and rotate
ble-lab --list                           scan for 10 s and report, then exit

--interval <seconds>   how long each identity stays on air (default 2, min 0.2)
--seconds <seconds>    stop after this long; default is until Ctrl-C
--loop                 after the last name, start again at the first
--json                 one JSON object per event, for scripting
--quiet                only errors
```

`Ctrl-C` stops cleanly, so the controller releases the advertisement.

### Seeing it from another device

- **iPhone/Android:** install nRF Connect or LightBlue, scan, look for the name
  and the `8EC90001-…` service UUID.
- **Another Mac:** `./ble-lab --list` and look for `[ble-lab]`.

## Permission

macOS asks once whether your terminal may use Bluetooth. If you answered no, or
a script answered for you:

**System Settings → Privacy & Security → Bluetooth** → enable your terminal
(Terminal, iTerm, or the app that launched the command).

## What this tool deliberately does not do

The test suite asserts every one of these, so a later edit cannot quietly add
them:

- **No connecting.** It never calls `connect` on a peripheral.
- **No pairing or bonding.**
- **No reading or writing characteristics.**
- **No service discovery** on anyone else's device.
- **No shelling out** to `blueutil`, `hcitool` or anything else.
- **No network access.**

It advertises, and it scans. That is all. It cannot touch another device, and it
cannot knock one off the air.

## Test

```sh
bash tests/run.sh
```

Three suites, 29 checks: packet arithmetic (including the 8/9/26/27-byte
boundaries), argument handling and exit codes, and the safety assertions above.

## Test only your own hardware

Broadcasting a BLE identity is not itself an attack, but a stream of fake
devices in a shared space is interference with other people's devices. Run it at
home, on your own gear. Do not run it in an office, a café, a hotel or a
conference.

## Licence

MIT.
