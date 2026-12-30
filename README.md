# தமிழ் செயலி · Tamil App

மேக் கணினிக்கான இலவசத் தமிழ் அகராதி: சொல் தேடல், வினை வடிவங்கள், பொறியியல் மற்றும் மருத்துவக் கலைச்சொற்கள், வட்டாரச் சொல் சேகரிப்பு, ஆசிரியர் ஆய்வு, தமிழ்–ஆங்கில மொழிபெயர்ப்பு. எல்லாம் உங்கள் மேக்கிலேயே இயங்கும்.

A free Tamil dictionary for the Mac. Look up words, see every verb form, find engineering and medical terms, collect the words people use where you live, have them reviewed, and translate text and pictures between Tamil and English. Everything runs on your own Mac.

![Looking up a word](docs/look-up.png)

## Please read first

- **Certificates are not official.** இந்தச் செயலி தரும் சான்றுகள் அதிகாரப்பூர்வமானவை அல்ல. The certificates this app makes are a record of who reviewed which words. They have no legal or professional standing. This may change later.
- **Do not rely on the translator for medical or safety decisions.** கணினி மொழிபெயர்ப்பு தவறாக இருக்கலாம். மருத்துவ அல்லது பாதுகாப்பு முடிவுகளுக்குப் பயன்படுத்த வேண்டாம்.
- **Dictionary words can be wrong.** They come from public sources and are marked "Not reviewed yet" until an author approves them.

## What it does

| | |
|---|---|
| **Look up a word** | About 273,000 entries. Search in Tamil, in English, or in English letters (`yanai` finds யானை). Search for a verb form such as வந்தான் and it takes you to வா. |
| **Verbs** | About 1,800 verbs in past, present and future, for he, she, it, I, you, we and they. |
| **Names, places, animals, plants, people, things** | Browse by list. People and animals can be filtered by male and female, and pairs such as மாணவன் and மாணவி are shown together. |
| **Engineering and medicine** | About 83,600 engineering terms and 44,500 medical terms, plus science and other subjects. About 21,000 terms have an explanation in Tamil. |
| **Add your own words** | Mark a word with its country, district, town, religion or community. These describe the word, never you, and all are optional. |
| **Author review** | Tamil authors correct words, match them to English and scientific names, and approve them. Scientific names can be checked with GBIF. |
| **Expert review** | Authors send words to engineering, medical or science experts, who approve them with a PIN-protected digital signature. The app makes a PDF certificate and shows if a word was changed after signing. |
| **Pictures, sound, video** | About 6,600 animals, plants, places and everyday things have a picture, and 1,800 words have a recording by a volunteer. You can add your own pictures, recordings and videos of up to 60 seconds. |
| **Translate** | Tamil to English and English to Tamil, for text and for pictures. Works without the internet. The dictionary shows its own words for technical terms, so you can compare. Pictures need clear, printed text; handwriting is not read. |

![Engineering terms](docs/engineering.png)
![An animal with its picture](docs/animals.png)
![Translating](docs/translate.png)
![Verb forms](docs/verbs.png)
![Author review](docs/author-review.png)
![A certificate, marked as not official](docs/certificate.png)

The people in these pictures are made up. The elephant is by Yathin S Krishnappa, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/), from [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Elephas_maximus_(Bandipur).jpg).

## Install

You need macOS 15 or newer. In Terminal:

```sh
xcode-select --install      # Apple's Command Line Tools, if you do not have them
git clone https://github.com/Deniston-Antony/Tamil-App.git
cd Tamil-App
./setup.sh
open "build/Tamil App.app"
```

`setup.sh` builds the app and downloads the translator, about 500 MB, once. The translator also needs a Mac with Apple silicon and Python 3.12 or newer (`brew install python`). For the dictionary alone, with no downloads, run `./setup.sh --no-translator`.

To keep the app, drag it from the `build` folder to Applications. It takes about 110 MB, and the translator about 520 MB. After that you can delete the `.build` folder.

**To remove everything**, delete the app and the folder `~/Library/Application Support/Tamil App`. That folder also holds the words you added, so copy it first if you want to keep them.

## How a word gets approved

1. **Anyone** adds a word, or picks one from the dictionary.
2. **An author** corrects it and approves it, sends it back with a note, or rejects it. Everyday words need nothing more.
3. **For a technical word**, the author can send it to one group of experts: engineering, medicine or science. Experts see only what was sent to them.
4. **The expert** approves with a PIN. The app signs the word and makes the certificate.

If anyone edits the word later, the approval ends and the word goes back for review.

For now all of this happens on one Mac, where people share the app through profiles.

## Your data

Words, pictures, profiles and certificates stay on your Mac, in `~/Library/Application Support/Tamil App`. The app has no account and no tracking. It goes online only to fetch pictures and recordings from Wikimedia Commons as you look at them, and to check a scientific name with GBIF when you press the button. Translation never leaves your Mac.

Profiles and PINs keep the roles apart when several people share the app. They do not protect your words from someone who can already use your Mac account.

Profiles do not ask for anyone's religion or community. Words that insult people are hidden unless an author chooses to show them.

## Planned

- Official certification, if the right partners can be found
- Sending words to authors and experts on other computers
- A ready-made download, so that nobody has to use Terminal

## Help improve it

The most useful help is checking words. The 52 male and female pairs were drafted for this app and need checking by Tamil speakers: see [Data/gender_pairs.tsv](Data/gender_pairs.tsv). Corrections to other words are best made at the source, in [Tamil Wiktionary](https://ta.wiktionary.org/) or [Wikidata](https://www.wikidata.org/), so that everyone gets them.

<details>
<summary>For developers</summary>

The app is written in Swift and SwiftUI, with SQLite for the words. There is no Xcode project; the Command Line Tools are enough.

| | |
|---|---|
| `Sources/TamilCore` | Search, reviews, signatures, certificates, media, translator |
| `Sources/TamilApp` | The screens |
| `Tools/helper.py` | Runs the translation models and reads Tamil in pictures. It starts when needed and stops after two quiet minutes. |
| `Tools/build_database.py` | Builds the word database from `Data/` |
| `Tools/prepare_data.py` | Shows how the files in `Data/` were made from the public sources |

Run the tests after `./build.sh`:

```sh
swift test
```

With the Command Line Tools alone, `swift test` may not find its testing plug-in. Then use:

```sh
swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

If you see an error about `SwiftUIMacros`, your tools have a newer SDK than they can build with. `build.sh` handles this by itself. For `swift test`, choose an older one first, for example `export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`.

The pictures on this page come from `"build/Tamil App.app/Contents/MacOS/TamilApp" --snapshot <folder>`.

</details>

## Credits

This app exists because other people shared their work:

- **Words:** [Tamil Wiktionary](https://ta.wiktionary.org/), including terms given by [Tamil Virtual Academy](https://www.tamilvu.org/); [English Wiktionary](https://en.wiktionary.org/) through [kaikki.org](https://kaikki.org/dictionary/Tamil/); the dictionaries of Manavai Mustafa on [Tamil Wikisource](https://ta.wikisource.org/); [Wikidata](https://www.wikidata.org/); [FrequencyWords](https://github.com/hermitdave/FrequencyWords)
- **Pictures and voices:** the photographers of [Wikimedia Commons](https://commons.wikimedia.org/) and the speakers of [Lingua Libre](https://lingualibre.org/), each named beside their work in the app
- **Translation:** [IndicTrans2](https://github.com/AI4Bharat/IndicTrans2) by AI4Bharat, run with [CTranslate2](https://github.com/OpenNMT/CTranslate2)
- **Reading Tamil in pictures:** [Tesseract](https://github.com/tesseract-ocr/tesseract)

Every source, with its licence, is in [CREDITS.md](CREDITS.md) and on the Credits page of the app.

## Licence

The code is © 2026 Deniston Antony, under the [MIT licence](LICENSE). The word files in `Data/` keep the licences of their sources, mostly CC BY-SA 4.0 and CC0: see [Data/LICENSE.md](Data/LICENSE.md).
