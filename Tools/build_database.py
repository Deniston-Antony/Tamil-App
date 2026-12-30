#!/usr/bin/env python3
"""Builds the app's word database from the files in Data/.

Usage: python3 Tools/build_database.py <Data folder> <output .sqlite>
Needs only the Python that comes with Apple's Command Line Tools.
"""
import gzip
import hashlib
import json
import os
import re
import sqlite3
import sys

SCHEMA = """
CREATE TABLE entry(
  id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, tamil TEXT NOT NULL, also TEXT, english TEXT,
  keys TEXT, meanings TEXT, explanation TEXT, roman TEXT, pos TEXT, gender TEXT, subjects TEXT, scientific TEXT, labels TEXT,
  insulting INTEGER NOT NULL DEFAULT 0, picture TEXT, source TEXT NOT NULL, page TEXT, rank INTEGER NOT NULL,
  common INTEGER NOT NULL DEFAULT 0, usual TEXT);
CREATE TABLE subject(key TEXT PRIMARY KEY, tamil TEXT, english TEXT, grp TEXT, position INTEGER, count INTEGER);
CREATE TABLE entry_subject(subject TEXT, entry_id INTEGER, PRIMARY KEY(subject, entry_id)) WITHOUT ROWID;
CREATE TABLE entry_label(type TEXT, value TEXT, entry_id INTEGER, PRIMARY KEY(type, value, entry_id)) WITHOUT ROWID;
CREATE TABLE form(form TEXT, entry_id INTEGER, tense TEXT, person TEXT);
CREATE TABLE pair(kind TEXT, english TEXT, common TEXT, male TEXT, male_english TEXT, female TEXT, female_english TEXT);
CREATE TABLE picture(file TEXT PRIMARY KEY, artist TEXT, licence TEXT, licence_url TEXT, width INTEGER) WITHOUT ROWID;
CREATE TABLE recording(tamil TEXT, file TEXT, speaker TEXT, licence TEXT, licence_url TEXT);
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
"""
# 'M*' keeps Tamil vowel signs inside words. Without it, search splits words at every vowel sign.
FINISH = """
CREATE INDEX entry_tamil ON entry(tamil);
CREATE INDEX entry_kind ON entry(kind, rank, common);
CREATE INDEX entry_english ON entry(english COLLATE NOCASE) WHERE kind = 'term';
CREATE INDEX entry_scientific ON entry(scientific) WHERE scientific IS NOT NULL;
CREATE INDEX entry_picture ON entry(kind) WHERE picture IS NOT NULL;
CREATE INDEX form_form ON form(form);
CREATE INDEX form_entry ON form(entry_id);
CREATE INDEX recording_tamil ON recording(tamil);
CREATE VIRTUAL TABLE entry_fts USING fts5(tamil, also, english, roman, content='entry', content_rowid='id',
  tokenize="unicode61 remove_diacritics 2 categories 'L* N* Co M*'");
INSERT INTO entry_fts(entry_fts) VALUES('rebuild');
INSERT INTO entry_fts(entry_fts) VALUES('optimize');
ANALYZE;
"""


def rows(folder, name):
    path = os.path.join(folder, name)
    if not os.path.exists(path):
        print(f"  (no {name}, skipped)")
        return
    with gzip.open(path, "rt", encoding="utf8") as f:
        for line in f:
            yield line.rstrip("\n").split("\t")


def uid(*parts):
    return hashlib.sha1("|".join(parts).encode("utf8")).hexdigest()[:16]


def keys_of(meanings):
    """Short search keys: 'to come, arrive (somewhere)' gives |come|arrive|."""
    out = []
    for m in meanings:
        m = re.sub(r"\([^)]*\)", "", m)
        for part in re.split(r"[;,:]", m):
            part = re.sub(r"^(to|a|an|the)\s+", "", part.strip().lower()).strip(" .")
            if part and len(part) <= 40 and part not in out:
                out.append(part)
    return "|" + "|".join(out[:24]) + "|"


# The same Tamil word, but another living thing: உழுவை is a tiger in the dictionary and a kind of ray in the species list.
NOT_THE_SAME = set("உழுவை ஆலா நாரை நண்டு பசளி வள்ளி பூஞ்சை".split())


# A later meaning like these is shown on the word's own page, but not in the lists: மணி is a bell there.
INTIMATE = re.compile(r"\b(penis\w*|vagina\w*|vulva\w*|semen|testic\w*|scrotum|clitoris|sexual\w*|coitus|copulat\w*|pudend\w*|genital\w*|nipples?|breasts?|buttocks?|anus|prostitut\w*|whore\w*"
                      r"|harlot\w*|pubic|phall\w*|orgasm\w*|masturbat\w*|womb)\b", re.I)
# Words where the first meaning in the dictionary is the everyday one after all.
FIRST_IS_RIGHT = set("""என்று நின்று செல்ல அனைத்து என்னை அவை அணி குழி சமம் தொல்லை நெய் காய் முறுக்கு ஈரல் யூதம் நதி தேக்கு கரை ஆடி வாசி தாழ் இருமை தாரை வாட்டம்
    சாட்டியம் வெடி பரம்பரை""".split())


class Builder:
    COLUMNS = ("uid", "kind", "tamil", "also", "english", "keys", "meanings", "explanation", "roman", "pos", "gender",
               "subjects", "scientific", "labels", "insulting", "picture", "source", "page", "rank", "common", "usual")

    def __init__(self, folder, out):
        self.folder, self.seen = folder, {}
        if os.path.exists(out):
            os.remove(out)
        self.db = sqlite3.connect(out)
        self.db.executescript("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF; PRAGMA cache_size=-200000;" + SCHEMA)
        self.by_science, self.by_name, self.alive = {}, {}, {}
        self.uses = {word: int(count) for word, count in rows(folder, "common_words.tsv.gz") or ()}
        # English word: the first Tamil word that Tamil Wiktionary gives for it.
        self.usual = {}
        for en, ta in rows(folder, "usual_translations.tsv.gz") or ():
            self.usual.setdefault(en, set()).add(ta)
        self.counted = set()

    def everyday(self, word, keys, forms=()):
        """How often the word is used, and the English words that it is the usual translation of."""
        usual = [k for k in keys.strip("|").split("|") if word in self.usual.get(k, ())]
        # Words that share a spelling share one count, so it goes to the first entry, which is the main one.
        counted = set(forms) | ({word} if word not in self.counted else set())
        self.counted.add(word)
        return {"common": sum(self.uses.get(w, 0) for w in counted), "usual": "|" + "|".join(usual) + "|" if usual else None}

    def add(self, key, **v):
        if key in self.seen:
            return self.seen[key]
        v.setdefault("rank", 5)
        v.setdefault("insulting", 0)
        subjects, labels = v.pop("subject_list", []), v.pop("label_list", [])
        v["uid"], v["subjects"] = key, ",".join(subjects) or None
        v["labels"] = json.dumps(labels, ensure_ascii=False) if labels else None
        cur = self.db.execute(f"INSERT INTO entry({','.join(self.COLUMNS)}) VALUES({','.join('?' * len(self.COLUMNS))})",
                              [v.get(c) or (0 if c in ("insulting", "rank", "common") else None) for c in self.COLUMNS])
        self.seen[key] = cur.lastrowid
        self.db.executemany("INSERT OR IGNORE INTO entry_subject VALUES(?,?)", [(s, cur.lastrowid) for s in subjects])
        self.db.executemany("INSERT OR IGNORE INTO entry_label VALUES(?,?,?)", [(t, x, cur.lastrowid) for t, x in labels])
        return cur.lastrowid

    def living(self):
        """Reads the animals, plants and other living things. general() takes the ones it also has, and rest_of_living() adds the others."""
        for row in rows(self.folder, "living_things.tsv.gz") or ():
            q, ta, en, sci, kind, about, file, artist, licence, licence_url, width, also = row
            if file:
                self.db.execute("INSERT OR IGNORE INTO picture VALUES(?,?,?,?,?)", (file, artist, licence, licence_url, int(width or 0)))
                self.by_science.setdefault(sci, file)
            self.alive[q] = row
            self.by_name.setdefault((ta, kind), []).append(q)

    def same_living(self, word, kind, keys, sci):
        """The living thing that a general word names: the same Tamil name and kind, and the same English name if it has one."""
        def agrees(q):
            # The dictionary's own scientific name may be a newer one for the same species, or belong to a wider group in the list.
            other, about = self.alive[q][3], self.alive[q][5]
            return not sci or " " not in other or other.split()[-1] == sci.split()[-1] or re.search(r"\b(sub)?(genus|family|order)\b", about)
        found = [q for q in self.by_name.get((word, kind), ()) if q in self.alive and word not in NOT_THE_SAME and agrees(q)]
        for q in found:
            english = self.alive[q][2].lower()
            if english and (f"|{english}|" in keys or f"|{english.split()[-1]}|" in keys):
                return self.alive.pop(q)
        return next((self.alive.pop(q) for q in found if not self.alive[q][2]), None)

    def word_pictures(self):
        """Pictures for everyday words such as chair and bridge. The Tamil and the English name must both agree."""
        for ta, en, file, artist, licence, licence_url, width in rows(self.folder, "word_pictures.tsv.gz") or ():
            row = self.db.execute("SELECT id FROM entry WHERE tamil=? AND source='enwiktionary' AND picture IS NULL AND kind!='verb' AND instr(keys,?)>0 ORDER BY id", (ta, f"|{en}|")).fetchone()
            if row:
                self.db.execute("INSERT OR IGNORE INTO picture VALUES(?,?,?,?,?)", (file, artist, licence, licence_url, int(width or 0)))
                self.db.execute("UPDATE entry SET picture=? WHERE id=?", (file, row[0]))

    def rest_of_living(self):
        for q, ta, en, sci, kind, about, file, *_, also in self.alive.values():
            self.add(uid("wikidata", q), kind=kind, tamil=ta, also=also, english=en or about or sci, keys=keys_of([en or sci, sci]),
                     meanings=json.dumps([m for m in (en, about) if m] or [sci], ensure_ascii=False), scientific=sci,
                     picture=file, source="wikidata", page=q, rank=3)

    def main_first(self, group):
        """Words with one spelling, the everyday one first: பாலம் is a bridge before it is anything else.
        That is the one that Tamil Wiktionary gives for a common English word."""
        def usual(r):
            hits = [i for i, k in enumerate(keys_of(r["e"]).strip("|").split("|")) if r["t"] in self.usual.get(k, ()) and " " not in k]
            return len(hits) if hits and (hits[0] < 3 or len(hits) > 1) else 0
        first, best = group[0], max(group, key=usual)
        a_form = re.search(r"\b(participle|infinitive|gerund|locative|vocative|instrumental|dative|synonym|alternative form|case) (three )?(case )?of\b", first["e"][0])
        if best is first or usual(first) or first["t"] in FIRST_IS_RIGHT or usual(best) < (2 if first["k"] == "verb" and not a_form else 1):
            return group
        return [best] + [r for r in group if r is not best]

    def general(self):
        groups, forms = {}, []
        for line in gzip.open(os.path.join(self.folder, "general_words.jsonl.gz"), "rt", encoding="utf8"):
            r = json.loads(line)
            groups.setdefault(r["t"], []).append(r)
        for r in (r for group in groups.values() for r in self.main_first(group)):
            keys = keys_of(r["e"])
            same = self.same_living(r["t"], r["k"], keys, r.get("s")) or [""] * 12
            sci = r.get("s") or same[3]
            # A picture must show the species that is named, not just a relative of it.
            picture = self.by_science.get(sci) or (same[6] if sci.split()[-1:] == same[3].split()[-1:] else "")
            rowid = self.add(uid("enwiktionary", r["p"], r["t"], r["e"][0]), kind=r["k"], tamil=r["t"], english="; ".join(e for i, e in enumerate(r["e"]) if i == 0 or not INTIMATE.search(e)),
                             keys=keys, meanings=json.dumps(r["e"], ensure_ascii=False), roman=r.get("r"), pos=r["p"],
                             **self.everyday(r["t"], keys, [f for _, _, f in r.get("v", [])]),
                             also=same[11], gender=r.get("g"), scientific=sci, label_list=r.get("l", []), insulting=r.get("x", 0),
                             picture=picture, source="enwiktionary", page=r["t"], rank=1)
            tense = {"pa": "past", "pr": "present", "fu": "future"}
            forms += [(f, rowid, tense[t], p) for t, p, f in r.get("v", [])]
        self.db.executemany("INSERT INTO form VALUES(?,?,?,?)", forms)

    def pairs(self):
        have = set(self.db.execute("SELECT DISTINCT tamil, kind FROM entry WHERE source='enwiktionary'"))
        with open(os.path.join(self.folder, "gender_pairs.tsv"), encoding="utf8") as f:
            next(f)
            for line in f:
                kind, en, common, male, male_en, female, female_en = line.rstrip("\n").split("\t")
                self.db.execute("INSERT INTO pair VALUES(?,?,?,?,?,?,?)", (kind, en, common, male, male_en, female, female_en))
                for word, meaning, gender in ((male, male_en, "male"), (female, female_en, "female")):
                    if (word, kind) in have:
                        self.db.execute("UPDATE entry SET gender=? WHERE tamil=? AND kind=? AND source='enwiktionary'", (gender, word, kind))
                        continue
                    self.add(uid("starter", kind, word), kind=kind, tamil=word, english=meaning, keys=keys_of([meaning]),
                             meanings=json.dumps([meaning]), gender=gender, source="starter", rank=1, **self.everyday(word, keys_of([meaning])))

    def terms(self):
        merged = {}
        for en, ta, subjects in rows(self.folder, "subject_terms.tsv.gz") or ():
            merged.setdefault((en, ta), []).extend(s for s in subjects.split(",") if s not in merged.get((en, ta), []))
        for (en, ta), subjects in merged.items():
            first, *rest = ta.split("; ")
            self.add(uid("tawiktionary", en, ta), kind="term", tamil=first, also="; ".join(rest), english=en, subject_list=list(dict.fromkeys(subjects)), source="tawiktionary", page=en, rank=6)

    def book(self, name, source="", subject=""):
        """Dictionaries printed as books. Each row can also name its own subjects and source."""
        for en, ta, explanation, *own in rows(self.folder, name) or ():
            first, *rest = ta.split("; ")
            subjects, origin = (own[0].split(","), own[1]) if own else ([subject], source)
            self.add(uid(origin, en, ta), kind="term", tamil=first or en, also="; ".join(rest), english=en,
                     explanation=explanation, subject_list=subjects, source=origin, page=en, rank=4)

    def recordings(self):
        self.db.executemany("INSERT INTO recording VALUES(?,?,?,?,?)", list(rows(self.folder, "recordings.tsv.gz") or ()))

    def finish(self):
        with open(os.path.join(self.folder, "subjects.json"), encoding="utf8") as f:
            for i, (key, (ta, en, grp)) in enumerate(json.load(f).items()):
                count = self.db.execute("SELECT count(*) FROM entry_subject WHERE subject=?", (key,)).fetchone()[0]
                self.db.execute("INSERT INTO subject VALUES(?,?,?,?,?,?)", (key, ta, en, grp, i, count))
        self.db.execute("INSERT INTO meta VALUES('format','1')")
        self.db.executescript(FINISH)
        self.db.commit()
        for kind, n in self.db.execute("SELECT kind, count(*) FROM entry GROUP BY kind ORDER BY 2 DESC"):
            print(f"  {kind}: {n}")
        self.db.execute("VACUUM")
        self.db.close()


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    b = Builder(sys.argv[1], sys.argv[2])
    b.living()
    b.general()
    b.word_pictures()
    b.rest_of_living()
    b.pairs()
    b.terms()
    b.book("medical_dictionary.tsv.gz", "mustafa-medical", "medicine")
    b.book("industrial_terms.tsv.gz", "tn-industrial", "industry")
    b.book("technology_dictionary.tsv.gz")
    b.recordings()
    b.finish()
    print(f"Built {sys.argv[2]} ({os.path.getsize(sys.argv[2]) / 1e6:.0f} MB)")
