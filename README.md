# Silent Pool

![The menu](docs/menu.jpg)

Pool for the Mac trackpad. Pull a finger back, push it through, and the cue does the same. 1 to 4 players: on one Mac, against bots, or online with a six-letter code.

- **8-Ball**, **9-Ball** and **Cutthroat**, up to first to 5 racks
- **Pool Golf**: 18 trick tables with a par. Fewest shots wins.
- **Pranks**: while someone else shoots, walk round the table and put them off. There are eight, and each does something different: a pool ball cracks their screen, a slap spins their head, a rubber chicken turns them upside down. They can be switched off.
- Bots from Rookie to Pro, and eight cues to choose from
- An aiming line that shows where both balls go
- Four photographed rooms, a scoreboard, match stats and rematches
- The score bar and the rail on the right show which balls are sunk, and in what order

| | |
|---|---|
| ![8-Ball](docs/match.jpg) | ![Lining up a shot](docs/aim.jpg) |
| ![Waiting for your turn](docs/people.jpg) | ![The prank wheel](docs/wheel.jpg) |
| ![Hit by a pool ball](docs/ball.jpg) | ![Hit by a rubber chicken](docs/chicken.jpg) |

This is an early version.

## Play

You need an Apple silicon Mac (M1 or newer) with a trackpad and macOS 14 or later.

Download `Silent Pool.zip` from [Releases](https://github.com/knm2412/silent-pool/releases), unzip it and open the app. It is not signed with an Apple developer account, so macOS stops it the first time: go to System Settings, Privacy & Security, scroll down and press Open Anyway.

To play online, one player picks **Online**, then **Host a game**, and sends the code. Everyone needs the same version.

## Controls

| Do | To |
| --- | --- |
| One finger, back then forward | Shoot |
| Two fingers, sideways / up and down | Aim / tilt the view |
| Click and slide | Spin (double click for the middle) |
| Hold Space | Look from above |
| B, before the break | Move the cue ball behind the line |
| Esc | Pause |

While someone else shoots:

| Do | To |
| --- | --- |
| Slide on the trackpad | Look round |
| W A S D | Walk |
| Click | Use what you hold |
| Hold Tab, or press 1 to 8 | Choose a prank |
| Space | Duck |
| V | Watch the table |

Native Swift and Metal. The table, balls and sounds are made in code. The rooms and the wood, wool and leather are photographs and scans from [Poly Haven](https://polyhaven.com) (CC0), packed by `tools/pack.swift` and `tools/fine.swift`.

## Building

Needs an Apple silicon Mac with macOS 14 and the Xcode Command Line Tools.

    ./build.sh      # makes build/Silent Pool.app
    ./test.sh       # physics, rules, stroke, bots and online play, side by side

The app tests itself without showing a window: `--hands`, `--soak`, `--pair [far] [chaos]`, `--idle`, `--bench`, `--shots <folder>`, `--clips <folder>`.
