#!/usr/bin/env python3
"""The translator and Tamil picture reader behind Tamil App. It works without the internet.

The app starts this program and sends one JSON request per line:
    {"id": "1", "do": "translate", "to": "ta", "text": "..."}      "to" is "ta" or "en"
    {"id": "2", "do": "read", "image": "/path/to/picture.png"}
Each answer is one JSON line: {"id": "1", "text": "..."} or {"id": "1", "error": "..."}.

Translation: IndicTrans2 by AI4Bharat (MIT licence), run with CTranslate2 (MIT licence).
Picture reading: Tesseract (Apache 2.0) through tesserocr (MIT licence).
"""
import json
import os
import re
import sys

MODELS = sys.argv[1] if len(sys.argv) > 1 else "."
TAGS = {"ta": ["eng_Latn", "tam_Taml"], "en": ["tam_Taml", "eng_Latn"]}
FOLDER = {"ta": "en-ta", "en": "ta-en"}
LONGEST = 150  # pieces per sentence that the model handles well
loaded = {}

# ------------------------------------------------------------------ letters
# IndicTrans2 reads and writes Tamil in Devanagari letters, which sit 0x280 places earlier in Unicode.


def to_model(text):
    return "".join(chr(ord(c) - 0x280) if 0x0B80 <= ord(c) <= 0x0BEF else c for c in text)


def from_model(text):
    out = []
    for c in text:
        o = ord(c) - 0x900
        if not 0 <= o <= 0x6F or c in "\u0964\u0965":
            out.append("." if c in "\u0964\u0965" else c)
            continue
        if 0x15 <= o <= 0x28 and o != 0x1C and (o - 0x15) % 5 not in (0, 4):
            o = 0x15 + 5 * ((o - 0x15) // 5)  # Tamil has one letter where Devanagari has four
        elif o in (0x2B, 0x2C, 0x2D):
            o = 0x2A
        elif o == 0x36:
            o = 0x37
        out.append(chr(0xB80 + o))
    return "".join(out)


# ------------------------------------------------------------------ sentences

SHORT = re.compile(r"\b(Dr|Mr|Mrs|Ms|Prof|St|Fig|No|Vol|vs|etc|e\.g|i\.e|approx|Inc|Ltd|Jr|Sr)\.$|\b[A-Z]\.$|(^|[\s.\d])[\u0B80-\u0BFF]{1,3}\.$")
# Web and email addresses are swapped for a mark that the model copies unchanged.
ADDRESS = re.compile(r"https?://[^\s<>\"]+[^\s<>\".,;:!?)]|www\.[^\s<>\"]+[^\s<>\".,;:!?)]|[\w.+-]+@[\w-]+(?:\.[\w-]+)+")
MARK = re.compile(r"<?\s*(?:ID|ஐடி|ஐ\.\s*டி\.?|ஆய்டி)\s*(\d)\s*>?(?:[a-z]{1,2}\b)?")
UNITS = re.compile(r"(?<![\u0B80-\u0BFF])(மி|கி|செ|மை)\s*\.\s*(கி|மீ|லி)(?![\u0B80-\u0BFF])(?:\s*\.)?(?=(\s?))")


def sentences(line):
    out, start = [], 0
    for m in re.finditer(r"[.!?]+[\"'”’)]*\s+", line):
        if not SHORT.search(line[start:m.end()].rstrip()):
            out.append(line[start:m.end()].strip())
            start = m.end()
    out.append(line[start:].strip())
    return [s for s in out if s]


def spaced(text):
    """Puts spaces around punctuation, as in the text the model learned from. Leaves 37.5 and 1,000 whole."""
    text = text.translate({0x2018: "'", 0x2019: "'", 0x201C: '"', 0x201D: '"', 0x2013: "-", 0x2014: " - ", 0x2026: "..."})
    text = re.sub(r"(\w)'(s|re|ve|ll|d|m|t)\b", r"\1 '\2", text)
    text = re.sub(r"(?<!\d)([.,:])|([.,:])(?!\d)", lambda m: f" {m.group(0)} ", text)
    return re.sub(r"\s+", " ", re.sub(r"([!?;()\[\]\"%])", r" \1 ", text)).strip()


def joined(text):
    """The reverse of spaced()."""
    text = re.sub(r"\s+([.,!?;:%)\]])", r"\1", text)
    text = re.sub(r"([(\[])\s+", r"\1", text)
    text = re.sub(r"(\w)\s*'\s*(s|re|ve|ll|d|m|t)\b", r"\1'\2", text)
    text = re.sub(r'"\s*([^"]*?)\s*"', r'"\1"', text) if text.count('"') % 2 == 0 else text.replace('"', "")
    text = re.sub(r"ஃ(?=\s|$)", ":", UNITS.sub(lambda m: f"{m.group(1)}.{m.group(2)}." + ("" if m.group(3) else " "), text))  # this letter never ends a Tamil word
    text = re.sub(r"\b(\w{1,4}\.) \1", r"\1", re.sub(r"\s+:", ":", text))  # "Mr. Mr. Kumar"
    return re.sub(r"\s+", " ", text).strip()


def model(to):
    if to not in loaded:
        import ctranslate2
        import sentencepiece
        folder = os.path.join(MODELS, FOLDER[to])
        # Four threads: quick enough, and leaves the rest of the Mac free.
        loaded[to] = (ctranslate2.Translator(folder, device="cpu", compute_type="int8", intra_threads=4),
                      sentencepiece.SentencePieceProcessor(model_file=os.path.join(folder, "model.SRC")))
    return loaded[to]


def pieces(text, to, spm):
    text = spaced(text)
    return spm.encode(text if to == "ta" else to_model(text), out_type=str)


def parts(sentence, to, spm):
    """Cuts a very long sentence at commas, or between words if it has none."""
    if len(pieces(sentence, to, spm)) <= LONGEST:
        return [sentence]
    out, current = [], ""
    for chunk in re.split(r"(?<=[,;:])\s+", sentence) if re.search(r"[,;:]\s", sentence) else sentence.split():
        if current and len(pieces(current + " " + chunk, to, spm)) > LONGEST:
            out.append(current)
            current = chunk
        else:
            current = (current + " " + chunk).strip()
    out.append(current)
    return [p for whole in out for p in ([whole] if len(whole.split()) < 2 or len(out) == 1 else parts(whole, to, spm))]


def translate(text, to):
    kept = []

    def keep(match):
        kept.append(match.group(0))
        return f"<ID{len(kept)}>"

    text = ADDRESS.sub(lambda m: keep(m) if len(kept) < 9 else m.group(0), text)
    done = translate_plain(text, to)
    if kept:
        done = MARK.sub(lambda m: kept[int(m.group(1)) - 1] if 0 < int(m.group(1)) <= len(kept) else m.group(0), done)
        done += "".join(" " + address for address in kept if address not in done)  # never lose an address
    return done


def translate_plain(text, to):
    translator, spm = model(to)
    has_words = re.compile(r"[A-Za-z]" if to == "ta" else r"[\u0B80-\u0BFF]")
    lines, batch = [], []
    for line in text.split("\n"):
        row = []
        for sentence in sentences(line):
            for part in parts(sentence, to, spm):
                if has_words.search(part):
                    row.append(len(batch))
                    batch.append(TAGS[to] + pieces(part, to, spm))
                else:
                    row.append(part)  # numbers and symbols stay as they are
        lines.append(row)
    done = []
    if batch:
        for r in translator.translate_batch(batch, beam_size=5, max_decoding_length=256, max_batch_size=1024, batch_type="tokens", repetition_penalty=1.05):
            out = "".join(r.hypotheses[0]).replace("\u2581", " ")
            done.append(joined(from_model(out) if to == "ta" else out))
    return "\n".join(" ".join(done[x] if isinstance(x, int) else x for x in row) for row in lines)


# ------------------------------------------------------------------ pictures

def even_light(grey):
    """Turns shadows and dim light into plain white paper, by comparing each spot with the paper around it."""
    import numpy as np
    from PIL import Image, ImageFilter
    small = grey.resize((max(1, grey.width // 8), max(1, grey.height // 8)), Image.BOX)
    paper = np.asarray(small.filter(ImageFilter.MaxFilter(15)).filter(ImageFilter.GaussianBlur(8)).resize(grey.size, Image.BILINEAR), "float32")
    even = np.where(paper < 45, 255, np.asarray(grey, "float32") / np.maximum(paper, 1) * 255)  # a very dark area is not paper
    return Image.fromarray(np.clip(even, 0, 255).astype("uint8"))


def tilt(grey):
    """How many degrees to turn the picture so that its lines are level. The gaps between lines are clearest then."""
    import numpy as np
    from PIL import Image, ImageFilter
    small = grey.copy()
    small.thumbnail((900, 900))
    shades = np.asarray(small.filter(ImageFilter.GaussianBlur(1.5)))
    darkest = np.percentile(shades, 7)
    if darkest > 250:
        return 0.0  # an empty page
    ink = Image.fromarray(np.where(shades <= darkest, 255, 0).astype("uint8"))

    def clearness(angle):
        rows = np.asarray(ink.rotate(angle, Image.BILINEAR), "float32").sum(axis=1)
        return float(((rows[1:] - rows[:-1]) ** 2).sum())
    rough = max(range(-15, 16), key=clearness)
    return max((rough + step / 5 for step in range(-5, 6)), key=clearness)


def read(path):
    from PIL import Image, ImageFilter, ImageOps
    from tesserocr import PyTessBaseAPI
    if "ocr" not in loaded:
        loaded["ocr"] = PyTessBaseAPI(path=MODELS, lang="tam")
    api = loaded["ocr"]
    picture = ImageOps.exif_transpose(Image.open(path))
    if picture.mode in ("RGBA", "LA", "P"):  # see-through parts become white paper
        picture = picture.convert("RGBA")
        picture = Image.alpha_composite(Image.new("RGBA", picture.size, "white"), picture)
    grey = picture.convert("L")
    side = max(grey.size)
    scale = 3000 / side if side > 3000 else 2 if side < 1100 else 1
    if scale != 1:
        grey = grey.resize((max(1, round(grey.width * scale)), max(1, round(grey.height * scale))), Image.LANCZOS)
    if sum(grey.resize((32, 32)).tobytes()) / 1024 < 110:  # light letters on a dark background
        grey = ImageOps.invert(grey)
    level = even_light(grey)
    angle = tilt(level)
    if abs(angle) >= 0.3:
        level = level.rotate(angle, Image.BICUBIC, expand=True, fillcolor=255)
        versions = [level]
    else:
        versions = [grey, level]
    versions.append(ImageOps.autocontrast(level.filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.GaussianBlur(0.8)), cutoff=(5, 40)))
    best, found = "", 0
    for version in versions:  # keep the version in which Tesseract is sure about the most words
        api.SetImage(version)
        api.SetSourceResolution(200)
        text = api.GetUTF8Text().translate({0x200C: None, 0x200D: None})
        sure = api.AllWordConfidences() if text.strip() else []
        if sum(max(0, c - 50) for c in sure) > found:
            best, found = text, sum(max(0, c - 50) for c in sure)
        if sure and min(sure) >= 80:
            break
    api.Clear()
    return re.sub(r"\n{3,}", "\n\n", "\n".join(line.strip() for line in best.split("\n"))).strip()


def answer(request):
    if request.get("do") == "translate":
        return translate(request["text"], request["to"])
    if request.get("do") == "read":
        return read(request["image"])
    raise ValueError("unknown request")


def main():
    sys.stdin.reconfigure(encoding="utf8")
    sys.stdout.reconfigure(encoding="utf8")
    for line in sys.stdin:
        reply = {}
        try:
            request = json.loads(line)
            reply["id"] = str(request.get("id", ""))
            reply["text"] = answer(request)
        except Exception as problem:  # one bad request must not stop the helper
            reply["error"] = f"{type(problem).__name__}: {problem}"[:300]
        print(json.dumps(reply, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
