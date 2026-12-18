<p align="center"><img src="docs/icona.png" width="128" alt="Routa icon"></p>
<h1 align="center">Routa</h1>
<p align="center">Equalizer, noise control, per-app volume and several outputs at once, from the Mac menu bar.</p>
<p align="center"><a href="https://github.com/bufii/Routa/releases/latest"><b>Download for Mac</b></a> · <a href="https://bufii.github.io/Routa/">Website</a></p>

<p align="center"><img src="docs/panel-fosc.png" width="360" alt="Routa panel with Silence mode on"></p>

Routa started as a companion for the Sony WF-1000XM5, but it works with any headphones or speakers. It installs no drivers and records or sends nothing.


## Features

- **Equalizer:** corrections based on measurements of each model (from [AutoEq](https://github.com/jaakkopasanen/AutoEq)), extra styles for every model (more bass, brighter, clear voice) and five sliders to fine-tune. An advanced mode gives ten bands from 31 Hz to 16 kHz, as sliders or as a curve you drag.
- **Silence:** a soft sound that masks noise while no music is playing. It fades out when music starts.
- **Music:** lifts quiet passages so outside noise doesn't creep in.
- **Volume boost:** recovers the volume the equalizer takes away and adds up to 12 dB, with a limiter to avoid clipping.
- **Enhancements:** loudness leveling (no video or ad louder than the rest), night mode (less bass and fewer explosions, clearer dialogue) and a more natural sound (blends the channels slightly, like speakers).
- **Fit to your hearing:** a two-minute test raises the frequencies you hear least.
- **Profiles:** save the noise mode, style, boost and enhancements under a name ("Study", "Train"…) and switch back in one click.
- **Automatic:** a style per kind of app (calls, music, podcasts, video) and a noise mode for each Wi-Fi network you go to.
- **Apps:** volume, mute and style for each app.
- **Outputs:** the same sound on several headphones or speakers at once, or different apps on each. Several Bluetooth headphones can be connected together, and a sync test lines them up.
- **One-click connect:** the antenna icon connects paired headphones and makes them the output. If Bluetooth is off or the headphones don't answer, the app says why and how to fix it.
- **Battery:** the level of each Bluetooth device (left, right and case when available), with a notification below 20 %.
- **Taps:** choose what 1, 2 and 3 taps do on each side (next or previous song, restart, skip 10 s back or forward, repeat, shuffle, volume, noise mode, boost…).
- **Any Sony:** noise cancelling, ambient sound and battery for Sony headphones with a control channel (protocol v1 and v2, detected on connection), even models not on the list. Voice prompts can be turned off. Taps and the wear sensor are WF-1000XM5 only for now.
- **Keyboard shortcuts:** ⌃⌥⌘N noise mode, ⌃⌥⌘S Silence, ⌃⌥⌘B boost, ⌃⌥⌘E equalizer and ⌃⌥⌘M night mode by default. They can be changed, and a small banner shows what each one did.
- **Colors:** pick the color of each noise mode and of the equalizer under Advanced › Customization.
- **Languages:** English, Catalan, Spanish, Basque, Galician, French, German, Italian and Portuguese. It follows the Mac's language, and you can change it from the gear menu or Advanced › Customization.
- **Chrome extension:** volume and style for each tab.
- **Remembers settings** for each model and switches when you change headphones. The menu bar icon shows headphones or a speaker depending on what is connected.

> [!WARNING]
> The volume boost can get very loud. Listening at high volume for a long time can permanently damage your hearing.

The panel has two tabs, **So** (Sound) and **Apps i sortides** (Apps and outputs), with sections that fold and unfold. Drag the handle at the bottom to make the panel taller.

| Sound | Apps | Outputs | Advanced |
|---|---|---|---|
| <img src="docs/panel-so.png" alt="Equalizer"> | <img src="docs/panel-apps.png" alt="Volume and style per app"> | <img src="docs/panel-sortides.png" alt="What plays on each output"> | <img src="docs/panel-avancat.png" alt="Taps, sensor and battery"> |

## Install

**The easy way:** download `Routa 1.3.2.dmg` from this repository's *Releases* page, open it and drag the app to Applications. It includes the Chrome extension and instructions.

The app is not signed with a paid Apple certificate, so macOS warns the first time. Open System Settings › Privacy & Security and click **Open Anyway**. If macOS says the app is damaged, run this once in Terminal:

```sh
xattr -dr com.apple.quarantine "/Applications/Routa.app"
```

**Build it yourself:** you need macOS 14.4 or later and Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/bufii/Routa.git
cd Routa
./build.sh
open Routa.app
```

`./test.sh` runs the tests and `./package.sh` makes the `.dmg` in `dist/`.

The first time, macOS asks for these permissions:

| Permission | What it is for |
|---|---|
| System audio capture | Processing the sound. If you deny it, nothing is heard while the app is processing. |
| Bluetooth | Noise control and battery on Sony headphones, and connecting headphones. |
| Control Spotify or Music | Only if you choose what taps do. |
| Notifications | Low battery alerts. |

If the manufacturer's app has its own equalizer turned on, set it flat, or both corrections add up.

Don't use Routa together with SoundSource or a similar app: both play the sound and you would hear it twice.

## Listening on more than one device

1. Go to **Apps & outputs** › **Outputs** and connect or switch on the outputs you want. You can connect several Bluetooth headphones at once.
2. Choose **Same on all** or **Choose for each** and pick which apps play on each output.
3. To change the equalizer or noise mode of one device, pick it under **Which device do you want to adjust?** on the Sound tab.

Each output uses the correction for its own model. Each device also has its own delay (Bluetooth much more than a cable): Routa delays the faster ones so they play together with the slowest, and a tick test lets you fine-tune each one by ear.

## Taps and sensor (WF-1000XM5)

Under **Advanced settings** you can set what each side does, pause when you take them out, auto power off, Speak-to-Chat and voice prompts. The earbuds remember these settings, also on your phone.

With custom taps on, Routa makes one side the "music" side and the other the "noise" side. Music-side taps reach the Mac as playback commands. Noise-side taps are counted over Sony's channel: Routa restores the mode you had and runs your action. One tap on the music side arrives exactly like the wear sensor's pause, so changing it means turning off pause-on-removal. With other brands (AirPods, for example) the Mac can't tell which side you tapped, so both sides do the same.

## Chrome extension

macOS doesn't separate the sound of browser tabs, so this needs an extension:

1. Open `chrome://extensions` and turn on **Developer mode**.
2. Choose **Load unpacked** and select the `chrome-extension` folder.
3. Go to the tab you want and click the extension icon.

All tabs of the window show up in one list. It follows Chrome's language and needs Chrome 116 or later. It asks to see your open tabs only to list them. While it controls a tab, full-screen video may stay inside the window: that's a Chrome limitation. It sends and stores no data.

## Supported devices

Routa detects the model by the ID the device reports over Bluetooth, so it works even if you renamed it. If it guesses wrong, choose the model under **Which model is it?**

| Model | Correction | Auto-detected | Noise control |
|---|:-:|:-:|:-:|
| Sony WF-1000XM5 | 5 styles | Yes | Yes, plus taps and sensor |
| Sony WF-1000XM4, WF-C700N, WH-1000XM4, WH-1000XM5, WH-1000XM6, WH-CH720N | Yes | Yes | Yes (untested) |
| Sony WF-C500, WH-CH520 | Yes | Yes | No ANC; battery |
| Any other Sony | Generic styles | As "other Sony" | If the model has it (untested) |
| Apple AirPods (2nd and 3rd gen), AirPods 4 and 4 (ANC), AirPods Pro (1st gen and 2), AirPods Max | Yes | Yes | No (use macOS) |
| Bose QuietComfort Ultra, Samsung Galaxy Buds2 Pro | Yes | By name | No |
| Any other headphones | Generic styles or imported | No | No |
| **Speakers:** MacBook speakers, Ultimate Ears WONDERBOOM, generic | Hand-made styles | Yes | No |

Speaker styles are not based on measurements (AutoEq only measures headphones): they are gentle adjustments. Only the **WF-1000XM5** have been tested with real hardware. For the other models the corrections have been checked by calculation.

### If your model isn't listed

<img src="docs/panel-altres.png" width="300" align="right" alt="Guide to adapt other headphones">

1. Choose **Other headphones**.
2. Find your model in the [AutoEq results](https://github.com/jaakkopasanen/AutoEq/tree/master/results) and download its `ParametricEQ.txt`.
3. Go to the gear menu › **Import an AutoEq correction…**
4. Fine-tune with the sliders.

<br clear="right">

## Adding a model

| What | Where | When |
|---|---|---|
| Name and sound correction | `Resources/headphones.json` | Always |
| Automatic detection | `modelUIDs` or `nameContains`, same file | Recommended |
| Noise control | `"noiseControl": "sony"` | Sony models |

Add an entry to `headphones.json`:

```json
{
  "id": "brand-model",
  "name": "Brand Model",
  "modelUIDs": ["e63 54c"],
  "nameContains": ["Model"],
  "presets": [
    {
      "name": "Corregit",
      "detail": "Corrected from this model's measurements.",
      "source": "AutoEq / measurement author",
      "bands": [
        {"type": "LSC", "freq": 105, "gain": -1.0, "q": 0.7},
        {"type": "PK", "freq": 1000, "gain": 1.5, "q": 1.4}
      ]
    }
  ]
}
```

- `type`: `PK` (peak), `LSC` (low shelf) or `HSC` (high shelf), as in AutoEq files. Up to 19 filters per style.
- `modelUIDs`: product and vendor ID in lowercase hex without leading zeros. Find them in System Information › Bluetooth: "Product ID: 0x0E63" and "Vendor ID: 0x054C" give `e63 54c`.
- `nameContains`: part of the original name. It fails if the user renamed the device, so the ID is better.

Then check and build: `./test.sh && ./build.sh`

## How it works

| File | Role |
|---|---|
| `AudioEngine.swift` | Captures the Mac's sound with a Core Audio *process tap* and plays it back processed |
| `DSP.swift` | Equalizer filters |
| `Theme.swift` | Colors you can change |
| `Language.swift` | Languages; the texts are in `Resources/translations.json` |
| `docs/index.html` | The project website (GitHub Pages) |
| `Booster.swift` | Leveling, natural sound, volume boost and limiter |
| `Isolation.swift` | Masking sound, quiet-passage lift, hearing test tone and output sync |
| `Remote.swift` | Tap actions |
| `Apps.swift` | Apps that are playing and their styles |
| `Outputs.swift` | Outputs, routing and connecting other headphones |
| `Headphones.swift` | Sony's Bluetooth protocol: noise, taps, sensor, battery and voice prompts |
| `Presets.swift` | Models and AutoEq import |
| `Automation.swift` | Battery, automatic styles, networks, shortcuts and profiles |
| `Model.swift`, `Panel.swift`, `Hud.swift`, `App.swift` | State and interface |

`tools/` has the programs that make the icon and the screenshots.

## Limitations

- It only processes the Mac's sound, not your phone's.
- The app is not notarized by Apple (see Install).
- Sony's protocol is unofficial, and a firmware update could break it.
- Tap song actions only work with Spotify and Music.
- The hearing test is not an audiogram: it compares each frequency with 1 kHz.
- Silence mode plays sound continuously, which can interfere if the headphones are also connected to another device.

## Credits and license

- Corrections: [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen (MIT). See [THIRD_PARTY.md](THIRD_PARTY.md).
- Protocol documentation: [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) and [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient). The code here is original.

Code under the [MIT license](LICENSE). Independent project, not affiliated with Sony, Apple, Bose or Samsung.
