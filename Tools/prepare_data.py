#!/usr/bin/env python3
"""Turns the raw public sources into the compact files in Data/.

You do not need this to run the app: the finished files are already in Data/.
It is here so anyone can see how they were made, or refresh them.

Usage:
    python3 Tools/prepare_data.py general    <kaikki.org Tamil .jsonl>                             (after "living")
    python3 Tools/prepare_data.py subjects   <tawiktionary-latest-pages-articles.xml.bz2>
    python3 Tools/prepare_data.py medical    <folder with med_A.json ... med_Z.json>
    python3 Tools/prepare_data.py industrial <ind_main.json>
    python3 Tools/prepare_data.py technology <folder with tech_1.json ... tech_3.json and sci_L.json ... sci_Z.json>
    python3 Tools/prepare_data.py living     <taxa.json> <credits.json>
    python3 Tools/prepare_data.py recordings <recordings.txt> <credits.json>
    python3 Tools/prepare_data.py pictures   <word_pictures.json> <credits.json>
    python3 Tools/prepare_data.py common     <FrequencyWords ta_full.txt>
    python3 Tools/prepare_data.py usual      <tawiktionary-latest-pages-articles.xml.bz2>      (after "general")
"""
import bz2
import gzip
import html
import json
import os
import re
import sys
import unicodedata
import urllib.parse

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Data")
TAMIL = re.compile(r"[\u0B80-\u0BFF]")
INVISIBLE = re.compile("[\u200b-\u200f\u2060\ufeff\u00ad]")


def tidy(text):
    """One spelling per letter, no invisible characters, single spaces."""
    text = unicodedata.normalize("NFC", INVISIBLE.sub("", text)).replace("\u00a0", " ")
    text = text.replace("எ..கு", "எஃகு")  # a letter that scanning turned into dots
    return re.sub(r"\s+", " ", text).strip()


def split_terms(text):
    """Splits 'a; b, c (x, y)' into terms, leaving commas inside brackets alone."""
    out, depth, cur = [], 0, ""
    for ch in text:
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth = max(0, depth - 1)
        if ch in ";,/" and depth == 0:
            out.append(cur)
            cur = ""
        else:
            cur += ch
    out.append(cur)
    seen, terms = set(), []
    for term in out:
        term = tidy(term).strip(" .:-–—")
        if term.count("(") != term.count(")"):
            term = tidy(re.sub(r"[()]", " ", term))
        if term and TAMIL.search(term) and term not in seen:
            seen.add(term)
            terms.append(term)
    return terms


def write_gz(name, lines):
    path = os.path.join(DATA, name)
    count = 0
    # A fixed timestamp keeps the file identical when the data has not changed.
    with open(path, "wb") as raw, gzip.GzipFile(filename="", fileobj=raw, mode="wb", mtime=0) as z:
        for line in lines:
            z.write((line + "\n").encode("utf8"))
            count += 1
    print(f"{name}: {count} rows, {os.path.getsize(path) / 1e6:.2f} MB")


def tsv(*fields):
    return "\t".join(re.sub(r"[\t\r\n]+", " ", f or "") for f in fields)


# ---------------------------------------------------------------- general words

PLACE = re.compile(
    r"^(Places|Cities|Towns|Villages|Countries|States|Union territories|Districts|District capitals|National capitals|"
    r"State capitals|Capital|Provinces|Provincial capitals|Rivers|Islands|Continents|Oceans|Seas|Mountains|Geographic and|"
    r"Republics of|Federal subjects|Ancient settlements|Administrative divisions of|Regions|Suburbs|Municipalities|Lakes)")
COMMON_PLACE = re.compile(
    r"^(Buildings|Landforms|Bodies of water|Rooms|Schools|Places of worship|Shops|Roads|Forests|Wetlands|Houses|Housing|"
    r"Buildings and structures|Natural features|Animal dwellings|Man-made structures)")
NAME = re.compile(r"(given names|surnames|^Hindu deities|^Tamil deities|^Gods|^Goddesses|^Individuals|^Biblical characters|^Islamic prophets)")
PERSON = re.compile(
    r"^(Male people|Female people|People|Occupations|Religious occupations|Male family members|Female family members|"
    r"Family members|Parents|Siblings|Children|Babies|Women|Men|Leaders|Heads of state|Nobility|Stock characters|Youth)$")
ANIMAL = re.compile(
    r"^(Animals|Mammals|Birds|Fish|Insects|Reptiles|Amphibians|Snakes|Felids|Canids|Cattle|Bovines|Cervids|Equids|Ursids|"
    r"Elephants|Cats|Dogs|Goats|Sheep|Horses|Pigs|Rodents|Lizards|Beetles|Butterflies|Bees|Termites|Mosquitoes|Owls|"
    r"Panthers|Fowls|Corvids|Columbids|Herons|True sparrows|Baby animals|Male animals|Female animals|Carps|Scombroids|"
    r"Parasites|Otocephalan fish|Beloniform fish|Crustaceans|Arachnids|Spiders|Mollusks|Primates|Monkeys|Parrots|"
    r"Poultry|Livestock|Perching birds|Ducks|Turtles|Frogs|Ants|Bats|Whales|Sharks|Squirrels|Crocodilians)$")
PLANT = re.compile(
    r"^(Plants|Trees|Flowers|Fruits|Vegetables|Root vegetables|Herbs|Spices and herbs|Grains|Legumes|Palm trees|Fig trees|"
    r"Water plants|Grasses|Bamboos|Nuts|Peppers|Greens|Alliums|Nightshades|Composites|Acacias|Spurges|Spices|Woods|"
    r".* (family|order|subfamily|tribe|subtribe|canoe) (plants|grasses))$")
THING = re.compile(
    r"^(Tools|Containers|Weapons|Spears|Swords|Polearms|Firearms|Clothing|Jewelry|Vehicles|Watercraft|Musical instruments|"
    r"String instruments|Foods|Breads|Snacks|Sweets|Desserts|Beverages|Alcoholic beverages|Dairy products|Meats|Condiments|"
    r"Furniture|Kitchenware|Cookware|Cutlery|Kitchen|Bedding|Footwear|Headwear|Books|Periodicals|Paper|Metals|Gems|Toys|"
    r"Machines|Simple machines|Fasteners|Locks|Clocks|Light sources|Fabrics|Fibers|Textiles|Cosmetics|Toiletries|Glass|"
    r"Ceramics|Materials|Coins|Currencies|Money|Fats and oils|Sugars|Explosives|Mobile phones|Writing instruments|"
    r"Measuring instruments|Medical equipment|Horse tack|Card games|Board games|Walls and fences|Architectural elements|"
    r"Roofing|Fuels|Bags|Minerals|Chemical elements|Software|Optical|Body parts|Body|Face|Bones|Organs|Hair)$")
MALE = re.compile(r"(^|:)(Male people|Male family members|Male animals|Gods|Male children)$|(?<!fe)male given names|(?<!Fe)Male given names")
FEMALE = re.compile(r"(^|:)(Female people|Female family members|Female animals|Goddesses|Female children|Women)$|[Ff]emale given names")
REGION = {
    "Kongu Tamil": "Kongu", "Sri Lankan Tamil": "Sri Lanka", "Jaffna Tamil": "Jaffna", "Madras Bhasai": "Chennai",
    "Chennai Tamil": "Chennai", "Nellai Tamil": "Nellai", "Kanyakumari Tamil": "Kanyakumari", "Malaysian Tamil": "Malaysia",
    "Singapore Tamil": "Singapore", "Batticaloa Tamil": "Batticaloa", "Madurai Tamil": "Madurai",
}
COMMUNITY = {"Brahmin Tamil": "Brahmin Tamil"}
RELIGION = {"Hinduism": "Hindu", "Christianity": "Christian", "Islam": "Muslim", "Jainism": "Jain", "Buddhism": "Buddhist"}
INSULT = {"derogatory", "offensive", "vulgar", "slur", "ethnic slur"}
SKIP_POS = {"character", "symbol", "punct", "punctuation mark", "romanization"}
BAD_FORM = {"negative", "imperative", "error-unrecognized-form", "participle", "perfect", "progressive", "effective", "adjectival"}


def verb_forms(entry):
    rows = []
    for f in entry.get("forms", []):
        tags = set(f.get("tags", []))
        tense = next((t for t in ("past", "present", "future") if t in tags), None)
        person = next((n for n, t in (("1", "first-person"), ("2", "second-person"), ("3", "third-person")) if t in tags), None)
        number = "s" if "singular" in tags else "p" if "plural" in tags else None
        form = tidy(f.get("form", ""))
        if not (tense and person and number) or tags & BAD_FORM or not re.fullmatch(r"[\u0B80-\u0BFF ]+", form):
            continue
        gender = next((g for g, t in (("m", "masculine"), ("f", "feminine"), ("h", "honorific"), ("n", "neuter"), ("e", "epicene")) if t in tags), "")
        rows.append([tense[:2], person + number + gender, form])
    return rows


KINDS = (("person", PERSON), ("animal", ANIMAL), ("plant", PLANT), ("place", COMMON_PLACE), ("thing", THING))
# Entries such as "past tense of ..." are forms of another word, not verbs of their own.
VERB_FORM = re.compile(r"\b(participle|infinitive|singular|plural|person|imperative|negative|tense|form|causative|passive|spelling)\b.*\bof\b", re.I)


VAGUE = set("form forms spelling synonym one kind name names type part thing something anything abbreviation plural singular vocative word term variant sense".split())


# Common English nouns that can only be one kind. A word whose first meaning is one of these goes in that list.
PLAIN = {w: kind for kind, words in {
    "person": """man men woman women person people human boy girl child children baby infant kid youngster youth adult elder teenager lady gentleman sir virgin bachelor spinster
        father mother parent parents son daughter brother sister wife husband spouse bride bridegroom groom widow widower uncle aunt nephew niece cousin grandfather grandmother grandparent grandson
        granddaughter grandchild twin twins orphan relative relatives kinsman kinsmen kin ancestor ancestors descendant heir son-in-law daughter-in-law father-in-law mother-in-law
        brother-in-law sister-in-law friend companion comrade lover beloved sweetheart enemy foe neighbour neighbor guest host hostess stranger inhabitant citizen resident foreigner refugee
        king queen prince princess emperor empress sovereign monarch ruler chief chieftain leader headman minister president governor mayor politician ambassador messenger officer official clerk secretary
        manager director chairman engineer doctor physician surgeon nurse midwife dentist pharmacist patient teacher professor lecturer instructor tutor student pupil disciple scholar scientist chemist
        philosopher mathematician astronomer astrologer author writer poet poetess novelist journalist reporter editor translator interpreter artist painter sculptor singer songstress musician drummer dancer actor
        actress comedian clown magician juggler lawyer attorney advocate judge magistrate witness police policeman constable soldier warrior captain commander guard watchman spy thief robber burglar
        murderer assassin criminal culprit prisoner slave servant maid maidservant worker workman laborer labourer employee employer apprentice farmer peasant cultivator ploughman ryot gardener shepherd
        shepherdess herdsman cowherd fisherman fisher hunter carpenter blacksmith goldsmith silversmith coppersmith smith mason bricklayer potter weaver tailor cobbler shoemaker barber hairdresser washerman washerwoman
        laundryman butcher baker cook sailor boatman driver pilot conductor passenger traveller traveler pilgrim merchant trader shopkeeper seller vendor dealer buyer customer broker banker accountant
        landlord tenant capitalist owner proprietor beggar monk nun priest priestess saint sage ascetic hermit prophet devotee worshipper believer atheist fool idiot hero heroine genius expert beginner
        member colleague partner player athlete wrestler champion winner swimmer rider charioteer speaker orator reader listener spectator hostage dwarf lesbian homosexual prostitute courtesan concubine eunuch
        miser drunkard liar gambler sinner bard minstrel craftsman artisan scribe mahout wizard witch sorcerer sorceress ventriloquist librarian headmaster headmistress principal""",
    "animal": """animal beast bird fish insect reptile horse mare stallion foal colt cow bull ox oxen bullock calf buffalo cattle goat sheep lamb ram ewe pig boar hog piglet donkey ass mule camel elephant
        tusker lion lioness tiger tigress leopard panther cheetah wolf fox jackal hyena dog bitch puppy cat kitten rat mouse mongoose squirrel rabbit hare hedgehog porcupine monkey ape langur gorilla chimpanzee
        bear deer stag doe fawn antelope gazelle giraffe zebra rhinoceros hippopotamus kangaroo bat whale dolphin otter crow raven sparrow pigeon dove parrot parakeet peacock peahen peafowl hen cock rooster
        chicken chick fowl duck duckling goose swan heron stork crane egret eagle hawk falcon vulture owl owlet cuckoo koel kingfisher woodpecker myna nightingale quail partridge ostrich penguin snake serpent cobra
        python viper lizard chameleon gecko crocodile alligator tortoise turtle frog toad tadpole shark eel crab lobster prawn shrimp oyster snail slug leech worm earthworm centipede millipede scorpion spider ant
        ants termite bee honeybee wasp hornet fly housefly mosquito butterfly moth caterpillar beetle cockroach cricket grasshopper locust bug bedbug louse lice flea dragonfly firefly glowworm dinosaur octopus squid
        jellyfish starfish blowfish cormorant shrew""",
    "plant": """plant tree shrub herb creeper flower blossom fruit vegetable vegetables grass weed bush bamboo reed palm coconut palmyra banana plantain mango jackfruit guava papaya pomegranate lemon grape grapes apple
        pear pineapple tamarind gooseberry fig cashew almond peanut groundnut walnut pistachio paddy wheat barley maize millet ragi sorghum chickpea lentil bean beans pea peas sesame mustard cumin coriander fenugreek
        pepper chilli chili ginger turmeric garlic onion potato tomato brinjal eggplant aubergine okra gourd pumpkin cucumber radish carrot beetroot cabbage cauliflower spinach greens moringa yam tapioca cassava
        sugarcane tobacco areca sandalwood teak neem margosa banyan peepal lotus waterlily lily rose jasmine marigold hibiscus oleander basil tulsi mint aloe cactus fern moss algae seaweed nutmeg clove cardamom
        cinnamon saffron myrobalan soapnut lablab mangosteen litchi lychee watermelon muskmelon melon strawberry cherry olive clusterbean""",
    "place": """place village town city country district province street road lane path highway bridge house home hut building palace fort fortress castle temple church mosque shrine monastery school college university
        library museum hospital clinic pharmacy hotel restaurant inn shop store market bazaar factory mill workshop farm field garden park orchard grove forest jungle desert mountain hill valley cave plateau river
        stream rivulet lake pond sea ocean beach shore seashore coast island peninsula bay gulf port harbour harbor airport station waterfall canal dam kingdom nation continent cemetery graveyard prison jail
        parliament theatre theater cinema stadium playground room kitchen bathroom bedroom hall toilet veranda courtyard suburb hamlet riverbank battlefield residence dwelling abode cowshed stable""",
    "thing": """book notebook pen pencil paper chair table bench bed cot cradle mat pillow blanket bedsheet door window lock key lamp candle lantern mirror comb clock bag sack box basket pot waterpot vessel bowl plate
        cup glass tumbler jug spoon ladle knife sword dagger axe sickle hammer saw screw needle thread rope chain wheel cart car bus train lorry truck bicycle motorcycle boat ship aeroplane airplane aircraft vehicle
        chariot plough spade shovel hoe crowbar broom bucket bottle umbrella shoe shoes sandal sandals slipper shirt trousers dress saree sari dhoti skirt cloth clothes clothing garment hat cap turban ring necklace bangle bracelet
        earring anklet jewel jewellery jewelry ornament coin money purse gun bow arrow spear shield drum flute bell trumpet instrument tool machine engine computer telephone phone television radio camera fan
        ball toy doll flag newspaper magazine photograph picture map brick tile stone pillar ladder gate fence net hook anchor oar saddle whip stick rod nail pin scissors tongs sieve pestle mortar grindstone
        milk curd curds yogurt buttermilk butter ghee honey sugar jaggery salt oil bread egg meat tea coffee food rice flour medicine pill gold silver iron copper brass bronze diamond pearl gem
        head hair eye ear nose mouth tooth teeth tongue neck throat shoulder arm hand elbow wrist finger thumb fingernail chest stomach belly waist hip leg thigh knee foot feet toe heel skin bone skull blood liver
        kidney lung lungs brain muscle nerve face forehead cheek chin lip lips beard moustache eyebrow eyelash eyelid navel armpit""",
}.items() for w in words.split()}


# Mistakes found by reading the finished lists: how the first meaning starts, and where the word belongs.
CORRECTED = (
    ("other", r"(ten|[Ss]un|the Sun|star|seed|instrument)$|(annual |salary, )income|evil spirit|unreasonably low|hairfall|stock, \(of money|Pongal, a solar|stealing|incompletely cooked|fear, |[^;]*\bcaste\b"
              r"|faeces|mourning|Old Tamil language|monster|juvenility|Labbay|a dismembered|Arabic|familiar face|elephant's trunk|trunk or proboscis|musth"),
    ("thing", r"nose-jewel|a small ornament|bouquet|masala|a spicy snack|wood$|palm( \(of a hand\))?$"),
    ("name", r"God(,|$)|the Supreme Being|Vishnu or Krishna"),
    ("person", r"(fe)?male( \(in general\))?$"),
)


# The gender of a person or animal, when its meaning says so: 'queen' is female.
GENDER = {
    "person": (r"\b(male|boy|lad|king|prince|emperor|(grand|step)?father(-in-law)?|husband|(grand|step)?son(-in-law)?|brother(-in-law)?|uncle|nephew|(bride)?groom|widower|gentleman|sir)\b",
               r"\b(female|\w*woman|\w*women\w*|womankind|girl|lady|queen|princess|empress|(grand|step)?mother(-in-law)?|(co-)?wife|(grand|step)?daughter(-in-law)?|sister(-in-law)?|aunt|niece|bride|widow|maid(servant)?|actress"
               r"|heroine|poetess|priestess|songstress|courtesan|lesbian|nun|midwife)\b"),
    "animal": (r"\b(male|bull|ox|rooster|cock|stallion|stag|drake)\b", r"\b(female|(?<!sea )cow|hen|mare|lioness|tigress|doe|ewe|peahen|bitch)\b"),
}


def gender_of(kind, gloss):
    # 'ox, cow, buffalo' names both, so it has none; 'a poet who praises a king' is about the poet.
    first = re.split(r"[;]|\b(?:of|who|whose|that|which|with|for|to|by)\b", re.sub(r"\([^)]*\)", "", gloss))[0]
    male, female = (bool(re.search(rx, first, re.I)) for rx in GENDER.get(kind, ("$^", "$^")))
    return "" if male == female else "male" if male else "female"


def plain_kind(gloss):
    """'doctor, physician' is a person. Only the first part of the first meaning counts."""
    if re.search(r"\b(karma|industrial plant|power plant)\b", gloss):
        return None
    words = re.findall(r"[a-z][a-z'-]*", re.split(r"[;,:]|\b(?:of|for|with|in|on|from|used|which|that|who|to|having|made|or|and|as|at|by|denoting|meaning|containing|called|like|where|whose)\b",
                                                 re.sub(r"\([^)]*\)", "", gloss.lower()))[0])
    if words and re.search(r"([a-z]{2}(man|woman|women|person|maker|keeper|seller)|[srtk]men)$", words[-1]) and words[-1] != "talisman":
        return "person"
    return PLAIN.get(words[-1]) if words else None


def heads(gloss):
    """The naming words of a meaning: 'house crow (Corvus splendens), a bird' gives {'crow', 'bird'}."""
    parts = re.split(r"[;,:]|\bor\b", re.sub(r"\([^)]*\)", "", gloss.lower()))
    parts = [re.split(r"\b(?:of|for|with|in|on|from|used|which|that|who|to|having|made)\b", p)[0] for p in parts]
    return {w[-1] for w in (re.findall(r"[a-z][a-z'-]+", p) for p in parts) if w} - VAGUE


def evidence(entry):
    """For each kind: is its category on the first meaning (True), or only guessed or on a later one (False)?"""
    found = {}
    for i, sense in enumerate(entry.get("senses", [])):
        for c in sense.get("categories", []):
            name, sure = (c.get("name") or "", "disamb" not in (c.get("source") or "")) if isinstance(c, dict) else (c, True)
            for kind, rx in KINDS:
                if rx.search(name):
                    found[kind] = found.get(kind, False) or (sure and i == 0)
    return found


def kind_words(path):
    """Counts the naming words of entries that can only be one kind, such as 'cobra' for animals."""
    out = {kind: {} for kind, _ in KINDS}
    for raw in open(path, encoding="utf8"):
        r = json.loads(raw)
        senses, found = r.get("senses", []), evidence(r) if r.get("pos") in ("noun", "name") else {}
        if len(found) == 1 and senses and (len(senses) == 1 or list(found.values())[0]):
            for w in heads((senses[0].get("glosses") or [""])[-1]):
                words = out[next(iter(found))]
                words[w] = words.get(w, 0) + 1
    return out


def kind_of(entry, meaning, words):
    """Categories in the source are partly guessed, so they only count when other words with that meaning agree."""
    found, names = evidence(entry), heads(meaning)
    alone = len(found) == 1 and len(entry.get("senses", [])) == 1  # this entry was counted in kind_words() itself
    best, most = "other", 0
    for kind, _ in KINDS:
        support = sum(max(0, words[kind].get(n, 0) - (1 if alone and kind in found else 0)) for n in names)
        sure = found.get(kind, False)
        counts = [words[kind].get(n, 0) for n in names]
        if sure or kind in found and support or counts and min(counts) > 0 and sum(counts) >= 3:
            score = support + (3 if sure else 0) + 0.5
            if score > most:
                best, most = kind, score
    return best


GENERIC = set("any the tree shrub herb plant flower grass bird fish fruit leaf seed root nut animal insect snake berry".split())
SCIENTIFIC = re.compile(r"\(([A-Z][a-z]+ (?:× ?)?(?!berry|fruit|emperor|character|figure|style|shankha)[a-z]{3,})(?=[),;]| (?:subsp|var|syn)\b)")


def scientific(meanings):
    """The scientific name in the first meaning, or in a later one for the same thing: 'goose; greylag goose (Anser anser)'."""
    names = [re.sub(r"^(an?|any|the)\s+|\s+(leaf|nut|tree|fruit|seed)$", "", p.strip()) for p in re.split(r"[;,]", re.sub(r"\([^)]*\)", "", meanings[0].lower()))]
    for g in meanings:
        m = SCIENTIFIC.search(g)
        if m and (g == meanings[0] or any(n and n not in GENERIC and re.search(rf"\b{re.escape(n)}\b", g.lower().split("(")[0]) for n in names)):
            return m.group(1)
    return ""


def known_species():
    """Scientific name, or its first word: animal or plant."""
    out, path = {}, os.path.join(DATA, "living_things.tsv.gz")
    for line in gzip.open(path, "rt", encoding="utf8") if os.path.exists(path) else ():
        sci, kind = line.split("\t")[3:5]
        if kind in ("animal", "plant"):
            out[sci] = kind
            out.setdefault(sci.split()[0], kind)
    return out


def general(path):
    def lines():
        kinds, words, species = {}, kind_words(path), known_species()
        for raw in open(path, encoding="utf8"):
            r = json.loads(raw)
            word, pos = tidy(r.get("word", "")), r.get("pos", "")
            if pos in SKIP_POS or not TAMIL.search(word):
                continue
            meanings, cats, tags = [], set(), set()
            for s in r.get("senses", []):
                gloss = tidy("; ".join(s.get("glosses", [])[-1:]))
                if gloss and gloss not in meanings:
                    meanings.append(gloss)
                tags |= set(s.get("tags", [])) | set(s.get("raw_tags", []))
                cats |= {c.get("name") if isinstance(c, dict) else c for c in s.get("categories", [])}
            cats.discard(None)
            if not meanings:
                continue
            has = lambda rx: any(rx.search(c) for c in cats)
            corrected = next((k for k, rx in CORRECTED if re.match(rx, meanings[0])), None) if pos in ("noun", "name") else None
            if corrected:
                kind = corrected
            elif pos == "verb":
                kind = "verb" if r.get("forms") and verb_forms(r) or not VERB_FORM.search(meanings[0]) else "other"
            elif pos == "name" and has(PLACE):
                kind = "place"
            elif has(NAME) and pos == "name":
                kind = "name"
            elif pos in ("noun", "name"):
                kind = plain_kind(meanings[0]) or kind_of(r, meanings[0], words)
            else:
                kind = "other"
            sci = "" if kind in ("verb", "person", "name", "place") else scientific(meanings)
            if sci and sci in meanings[0] and kind == "other" and not corrected:
                kind = species.get(sci) or species.get(sci.split()[0], "other")
            male, female = has(MALE), has(FEMALE)
            gender = "both" if male and female else "male" if male else "female" if female else gender_of(kind, meanings[0])
            labels = sorted({("region", v) for k, v in REGION.items() if k in cats} | {("community", v) for k, v in COMMUNITY.items() if k in cats} | {("religion", v) for k, v in RELIGION.items() if k in cats})
            roman = next((f["form"] for f in r.get("forms", []) if "romanization" in f.get("tags", [])), "")
            if not roman:
                m = re.search(r"\(([^()\u0B80-\u0BFF]+)\)", (r.get("head_templates") or [{}])[0].get("expansion", ""))
                roman = m.group(1) if m else ""
            row = {"t": word, "r": tidy(roman), "p": pos, "k": kind, "e": meanings[:12]}
            if gender:
                row["g"] = gender
            if labels:
                row["l"] = labels
            if tags & INSULT or "Tamil swear words" in cats:
                row["x"] = 1
            if sci:
                row["s"] = sci
            if kind == "verb":
                forms = verb_forms(r)
                if forms:
                    row["v"] = forms
            kinds[kind] = kinds.get(kind, 0) + 1
            yield json.dumps(row, ensure_ascii=False, separators=(",", ":"))
        print("  kinds:", dict(sorted(kinds.items(), key=lambda x: -x[1])))
    write_gz("general_words.jsonl.gz", lines())


# ------------------------------------------------ engineering, medical and other subjects

# Tamil subject name in Tamil Wiktionary: (short key, English name, group)
SUBJECTS = {
    "பொறியியல்": "engineering", "கட்டுமானவியல்": "construction", "மாழையியல்": "metallurgy", "கைத்தொழில்": "industry",
    "தொழில்": "industry", "அரக்குத்தொழில்": "industry", "நெசவுத்தொழில்": "textiles", "வேதிப்பொறியியல்": "chemical-engineering",
    "கணினி": "computing", "கணினியியல்": "computing", "கணினி அறிவியல்": "computing", "பொதுக்கணினியியல்": "computing",
    "கணினி மற்றும் மென்பொருள் சொற்கள்": "computing", "மென்பொருள்": "computing", "இணையம்": "computing",
    "தகவல் தொழில்நுட்பவியல்": "computing", "மின்னணுவியல்": "electronics", "மின்னனுவியல்": "electronics",
    "பாசனவியல்": "irrigation", "போக்குவரத்து": "transport", "வானூர்தியியல்": "transport", "பறப்பியல்": "transport", "தானுந்து": "transport",
    "மருத்துவம்": "medicine", "கால்நடையியல்": "veterinary", "உடற்செயலியல்": "physiology",
    "இயற்பியல்": "physics", "வேதியியல்": "chemistry", "உயிரியல்": "biology", "விலங்கியல்": "zoology", "தாவரவியல்": "botany",
    "கணிதம்": "mathematics", "கணிதவியல்": "mathematics", "புள்ளியியல்": "statistics", "நிலவியல்": "geology", "மண்ணியல்": "earth-science",
    "மீன்வளம்": "fisheries", "வேளாண்மை": "agriculture", "மரபியல்": "genetics", "வானியல்": "astronomy", "வானியற்பியல்": "astronomy",
    "புவியியல்": "geography", "உளவியல்": "psychology", "மனவியல்": "psychology", "உளத்தியல்": "psychology", "தடைய அறிவியல்": "forensics",
    "மானுடவியல்": "anthropology", "அறிவியல்": "science", "பறவையியல்": "zoology", "பறவைகள்": "zoology", "மீன்கள்": "zoology",
    "விலங்குகள்": "zoology", "பாலூட்டிகள்": "zoology", "பூச்சிகள்": "zoology", "தாவரங்கள்": "botany", "மரங்கள்": "botany",
    "பூக்கள்": "botany", "கானியியல்": "forestry",
    "மனையியல்": "home-science", "சட்டத்துறை": "law", "சட்டம்": "law", "சட்டவியல்": "law", "நிருவாகவியல்": "administration",
    "வங்கியியல்": "banking", "வணிகவியல்": "commerce", "வணிகம்": "commerce", "பொருளியல்": "economics", "மொழியியல்": "linguistics",
    "படையியல்": "military", "போரியல்": "military", "படைத்துறை": "military", "தத்துவம்": "philosophy", "மெய்யியல்": "philosophy",
    "அரசியல்": "politics", "அரசறிவியல்": "politics", "இறையியல்": "religion",
}
END_SECTION = re.compile(r"விளக்கம்|பயன்பாடு|உசாத்துணை|மேற்கோள்|தொடர்புடைய|மொழிபெயர்ப்பு|பிறமொழி|சொல்வளம்|மூல ஆவணம்|வின்சுலோ|எதிர்ச்சொ|ஒத்தச்சொ|சொற்தோற்றம்|ஆதாரங்கள்")
LABEL = re.compile(r"^''\s*([\u0B80-\u0BFF][\u0B80-\u0BFF .\-]*?)\.?\s*''\.?\s*")
LINK = re.compile(r"\[\[(?:[^|\]]*\|)?([^\]]+)\]\]")


def clean_line(text):
    text = re.sub(r"<!--.*?(-->|$)", "", text)
    text = re.sub(r"<small>.*?</small>|<ref.*?</ref>|<ref[^>]*/>", " ", text)
    text = LINK.sub(r"\1", text)
    text = re.sub(r"\[https?://\S*\s*([^\]]*)\]|https?://\S+", r"\1", text)
    text = re.sub(r"\{\{[^{}]*\}\}|<[^>]+>|\[\[|\]\]|\{\{|\}\}", " ", text)
    return re.sub(r"'{2,}", "", text)


def parse_page(text, everything=False):
    """Returns (subject keys, Tamil terms) for the English part of one page. With everything, terms without a subject too."""
    text = html.unescape(text)
    cats = [c.strip() for c in re.findall(r"\[\[பகுப்பு:ஆங்கிலம்-([^\]|]+)", text)]
    page_subjects = list(dict.fromkeys(SUBJECTS[c] for c in cats if c in SUBJECTS))
    collecting, loose, rows = True, [], []
    for line in text.split("\n"):
        line = line.strip()
        head = re.match(r"^(={2,})\s*(.*?)\s*=*\s*$", line)
        if head or line.startswith("{{"):
            if head and len(head.group(1)) == 2 and re.search(r"தமிழ்|மொழி\|(?!en)", head.group(2)):
                break
            if line.startswith("{{=மொழி=") or line.startswith("{{=தமி"):
                break
            if "பொருள்" in line or "ஆங்" in line or "மொழி|en" in line or "பெயர்ச்சொல்" in line or "வினைச்சொல்" in line or "உரிச்சொல்" in line:
                collecting = True
            elif END_SECTION.search(line):
                collecting = False
            continue
        if not collecting or not re.match(r"^:*[*#]+\s*[^*#:.\s]", line):
            continue
        body = re.sub(r"^:*[*#]+\s*", "", line)
        label = LABEL.match(body)
        subject = SUBJECTS.get(tidy(label.group(1)).strip(" .")) if label else None
        terms = split_terms(clean_line(body[label.end():] if label else body))
        terms = [t for t in terms if len(t) <= 90 and not re.search(r"[A-Za-z]{4,}|அகரமுதலி|பல்கலைக்கழக", t)]
        if not terms:
            continue
        if subject:
            rows.append(([subject], terms))
        else:
            loose += [t for t in terms if t not in loose]
    if loose and (page_subjects or everything):
        rows.append((page_subjects, loose[:12]))
    return rows


def english_pages(path):
    """Every page of Tamil Wiktionary with an English title."""
    title, buf, inside = None, [], False
    for line in bz2.open(path, "rt", encoding="utf8"):
        if "<title>" in line:
            title = html.unescape(re.search(r"<title>(.*?)</title>", line).group(1))
            continue
        if "<text" in line:
            inside, buf = True, [line[line.find(">") + 1:]]
        elif inside:
            buf.append(line)
        if inside and "</text>" in line:
            inside = False
            if title and re.match(r"[A-Za-z]", title) and ":" not in title:
                yield title, "".join(buf).split("</text>")[0]


def subjects(path):
    def lines():
        per = {}
        for title, text in english_pages(path):
            for keys, terms in parse_page(text):
                for k in keys:
                    per[k] = per.get(k, 0) + 1
                yield tsv(title, "; ".join(terms), ",".join(keys))
        print("  terms by subject:", dict(sorted(per.items(), key=lambda x: -x[1])))
    write_gz("subject_terms.tsv.gz", lines())


# ------------------------------------------------------------ public-domain dictionaries

def page_text(path):
    text = json.load(open(path, encoding="utf8"))["parse"]["text"]["*"]
    text = re.sub(r"<style.*?</style>|<span class=\"pagenum.*?</span></span>", "", text, flags=re.S)
    return text.replace("<b>தடித்த எழுத்துக்கள்</b>", "").replace("தடித்த எழுத்துக்கள்", "")


def book_entries(text):
    """Finds 'English : தமிழ் : விளக்கம்' entries that start with a bold English word."""
    starts = [m.start() for m in re.finditer(r"<b>\s*[A-Za-z][^<]{1,80}", text)] + [len(text)]
    for a, b in zip(starts, starts[1:]):
        block = html.unescape(re.sub(r"<[^>]+>", "", text[a:b]))
        parts = [tidy(p) for p in re.split(r"[:：]", block, maxsplit=2)]
        if len(parts) < 2 or not re.fullmatch(r"[A-Za-z0-9 ,.'’()/\-–&]{2,80}", parts[0]):
            continue
        english = parts[0].strip(" .,-")
        tamil, explain = parts[1], parts[2] if len(parts) > 2 else ""
        if len(tamil) > 130 or not TAMIL.search(tamil):
            tamil, explain = "", tidy(" ".join(parts[1:]))
        if TAMIL.search(tamil) or len(explain) > 25:
            yield english, "; ".join(split_terms(tamil)[:8]), explain[:1500]


def scanned_text(path):
    """Joins raw scanned pages and turns their wiki markup into the same shape as page_text."""
    text = ""
    for page in json.load(open(path, encoding="utf8")):
        page = re.sub(r"<noinclude>.*?</noinclude>|\[\[[^\[\]|:]+:[^\[\]]*\]\]", "", page, flags=re.S)
        text += "\n" + re.sub(r"\{\{[^{}]*\}\}|<[^>]+>|\[\[|\]\]|\{\{|\}\}", " ", page)
    return re.sub(r"'''(.+?)'''", r"<b>\1</b>", text, flags=re.S)


def medical(folder):
    rows = {}
    for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
        path, raw = os.path.join(folder, f"med_{letter}.json"), os.path.join(folder, f"med_raw_{letter}.json")
        text = scanned_text(raw) if os.path.exists(raw) else page_text(path) if os.path.exists(path) else ""
        if text:
            for en, ta, ex in book_entries(text):
                old = rows.get(en.lower())
                if not old or len(ex) + len(ta) > len(old[1]) + len(old[2]):
                    rows[en.lower()] = (en, ta, ex)
    write_gz("medical_dictionary.tsv.gz", (tsv(*r) for _, r in sorted(rows.items())))


def industrial(path):
    """This glossary is one long run of 'English : தமிழ்.' pairs, only some of them in bold."""
    text = tidy(html.unescape(re.sub(r"<[^>]+>", " ", page_text(path))))
    word = r"[A-Z][A-Za-z0-9 ,.'’()&\-]{1,60}?"
    rows = {}
    for m in re.finditer(rf"({word})\s*:\s*([^:]*?)(?=[.\s]+{word}\s*:|$)", text):
        en = re.sub(r"^[A-Z] (?=[A-Z])", "", m.group(1).strip(" .,-"))  # drop the chapter letter
        terms = split_terms(m.group(2))
        if terms and len(m.group(2)) < 160:
            rows.setdefault(en.lower(), (en, "; ".join(terms[:6]), ""))
    write_gz("industrial_terms.tsv.gz", (tsv(*r) for _, r in sorted(rows.items())))


# Field labels printed in the technology dictionary, such as (மின்.) for electrical: our subject key.
FIELDS = {
    "electrical": "மின் மின்னி", "mechanical": "எந் பல் பல்லி", "construction": "க கக சு எல் கட்", "aviation": "வானூ வானு வாணூ", "metallurgy": "உலோ உலோக",
    "automobiles": "தானி தாணி", "printing": "அச்சு தாள் தாளி நூ", "chemistry": "வேதி", "woodwork": "மர மரவே தச்சு அ வே", "engineering": "பொறி வரை",
    "space": "விண்", "plastics": "குழை குழைம", "workshop": "பட்", "physics": "இயற்", "mathematics": "கணி வடி கணித", "medicine": "நோயி நோ மருந் மருத் மருத்து",
    "casting": "வார்", "physiology": "உட உடலி உடல்", "refrigeration": "குளி குளிர்", "plumbing": "கம் கம்மி", "paints": "வண் வண்ண", "biology": "உயி உயிரி",
    "welding": "பற் பற்ற", "computing": "கணிப்", "botany": "தாவ தாவர", "zoology": "விலங்", "geology": "கனி கனிம மண்", "electronics": "தொ தொலை",
    "industry": "தோல் ஒளி", "psychology": "உள", "astronomy": "வானி",
}
FIELD_OF = {short: key for key, shorts in FIELDS.items() for short in shorts.split()}


def field_label(text):
    """Splits '(தானி.;மின்.) முன்னீடு' into (['automobiles', 'electrical'], 'முன்னீடு')."""
    m = re.match(r"^\(\s*([\u0B80-\u0BFF][\u0B80-\u0BFF .;,]{0,22})\)", text) or re.match(r"^\(?\s*([\u0B80-\u0BFF]{1,6}\.(?:\s*[\u0B80-\u0BFF]{1,3}\.)?)(?=\s)", text)
    if not m:
        return [], text
    label = m.group(1)
    whole = re.sub(r"[\s.,;]", "", label)
    if whole in FIELD_OF:
        keys = [FIELD_OF[whole]]
    else:  # two fields, as in '(தானி; மின்.)', or one written as two short words, as in '(மர. வே.)'
        keys = [FIELD_OF[x] for x in re.split(r"[\s.;,]+", label) if x in FIELD_OF]
    return (list(dict.fromkeys(keys)), text[m.end():].lstrip(" .)")) if keys else ([], text)


def technology_entries(text):
    starts = [m.start() for m in re.finditer(r"<b>\s*['‘]?[A-Za-z][^<]{0,80}", text)] + [len(text)]
    for a, b in zip(starts, starts[1:]):
        block = tidy(html.unescape(re.sub(r"<[^>]+>", "", text[a:b])))
        first = TAMIL.search(block)
        if not first:
            continue
        english = block[:first.start()].rstrip(" (:=.,-–'‘").strip()
        rest = block[len(block[:first.start()].rstrip(" ('‘")):].lstrip(" :=")
        english = re.sub(r"^([A-Za-z]) (?=\1)", "", english, flags=re.I)  # drop the chapter letter
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9 ,.'’()/\-–&:;]{1,70}", english) or english.count("(") != english.count(")"):
            continue
        fields, rest = field_label(rest)
        tamil, _, explanation = rest.partition(":")
        tamil = re.sub(r"\(\s*அ\s*\)", ";", tamil)  # short for அல்லது, "or"
        if not fields:
            fields, tamil = field_label(tidy(tamil))
        if len(tamil) > 110 or not explanation:
            tamil, explanation = ("", rest) if len(rest) > 110 else (rest, "")
        terms = split_terms(tamil)[:6]
        opening = re.match(r"([\u0B80-\u0BFF][\u0B80-\u0BFF \-]{1,45}?)\s*[;:(/]", explanation)
        if not terms and opening:  # the term was printed inside the explanation
            terms = split_terms(opening.group(1))
        if terms or len(explanation) > 25:
            yield english.strip(" :;"), "; ".join(terms), tidy(explanation)[:1500], ",".join(fields or ["technology"])


def technology(folder):
    rows, count = {}, {}
    # The 2002 book comes first. The earlier one only adds words that the later one does not have.
    for prefix, source in (("tech_", "mustafa-technology"), ("sci_", "mustafa-science")):
        have = {english for english, _ in rows}
        for name in sorted(os.listdir(folder)):
            if re.fullmatch(prefix + r"\w\.json", name):
                for en, ta, ex, fields in technology_entries(page_text(os.path.join(folder, name))):
                    key = (re.sub(r"\W+", " ", en.lower()).strip(), ta)
                    if key not in rows and key[0] not in have:
                        rows[key] = (en, ta, ex, fields, source)
    for r in rows.values():
        for f in r[3].split(","):
            count[f] = count.get(f, 0) + 1
    print("  terms by field:", dict(sorted(count.items(), key=lambda x: -x[1])))
    write_gz("technology_dictionary.tsv.gz", (tsv(*r) for _, r in sorted(rows.items())))


# ---------------------------------------------------------- living things and recordings

# Which list a living thing belongs to, from its short English description. The first match counts.
GROUPS = (
    ("other", r"\b(fung(us|i|al)|bacteri\w*|virus\w*|mushrooms?|yeasts?|micro\w+|protists?|protozoa\w*|moulds?|molds?|lichens?|archaea\w*|prokaryot\w*|\w*proteobacteria|ciliates?|unicellular|infectious|not animals|slime)\b(?! gnat)"),
    ("animal", r"\b(animals?|\w*birds?|mammals?|\w*fish(es)?|insects?|reptil\w*|\w*snakes?|\w*frogs?|toads?|amphibia\w*|butterfl\w+|moths?|beetles?|bugs?|spiders?|crabs?|mollus\w+|snails?|slugs?"
               r"|\w*monkeys?|langurs?|lemurs?|gibbons?|bats?|rodents?|rats?|mouse|mice|shrews?|lizards?|geckos?|skinks?|turtles?|tortoises?|sharks?|rays?|stingrays?|worms?|\w*worms?|leech\w*|ants?|termites?|bees?|wasps?"
               r"|hornets?|arachnida|\w*fl(y|ies)|mosquito\w*|mantis\w*|dinosaurs?|\w*saur(s|us|ian)?|dogs?|wolf|wolves|fox\w*|jackals?|bears?|cats?|tigers?|lions?|leopards?|cattle|cow|buffalo\w*|deers?|antelopes?|goats?|sheep|bovines?|ruminants?|felids?|canids?|canines?|camelids?|hyenas?|tapirs?|mammoths?|armadillos?|pangolins?|perissodactyl\w*"
               r"|horses?|pigs?|primates?|apes?|orangutans?|chimpanzees?|crustacea\w*|shrimps?|prawns?|lobsters?|arachnids?|scorpions?|homin\w+|humans?|corals?|sponges?|cnidaria\w*|echinoderm\w*|annelids?|squids?|octopus\w*"
               r"|owls?|ducks?|geese|parrots?|goose|swans?|thrush\w*|swifts?|petrels?|starlings?|turkey|penguins?|gulls?|terns?|larks?|finch\w*|warblers?|babblers?|flycatchers?|eagles?|crows?|doves?|pigeons?|cuckoos?|hornbills?|kingfishers?|woodpeckers?|sunbirds?|herons?|storks?|cranes?|vultures?|falcons?|breed|squirrels?|whales?|dolphins?|porpoises?"
               r"|cetacea\w*|carnivor\w+(?! plant)|bovid\w*|gastropod\w*|cephalopod\w*|bivalv\w*|\w*chordat\w*|\w*vertebrat\w*|arthropod\w*|marsupials?|ungulates?|lagomorph\w*|caecilians?|salamanders?|newts?|crocod\w+|boas?"
               r"|pythons?|vipers?|kraits?|cobras?|agamids?|\w+saurids?|\w+topsids?|toothcarps?|sea bass|marlins?|lampreys?|pheasants?|nightjars?|ibis\w*|mynas?|gazelles?|dormouse|orthopter\w*|hexapods?|weevils?|cockroach\w*"
               r"|myriapods?|mites?|malacostraca|decapods?|trematodes?|mantids?|tetrapods?|tunicates?|actinopterygii|mustelid\w*|giraff\w*|babirusa|elephant\w*|civets?|mongoos\w+|otters?|seals?|centipedes?|millipedes?|cicadas?|crickets?|grasshoppers?|multicellular eukaryotic)\b"),
    ("plant", r"\b(plants?|trees?|shrubs?|\w*flowers?|flowering|grass\w*|herbs?|ferns?|moss\w*|orchids?|palms?|legumes?|cultivars?|fruits?|berr(y|ies)|vegetables?|cereals?|bamboos?|cact\w+|alga(e|l)?|seaweeds?|vines?|conifer\w*"
              r"|crops?|citrus|figs?|rose family|photosynthetic|angiosperm\w*|gymnosperm\w*|nightshade\w*|gourds?|pepper|wheat|rice|onion|planta|botanical|\w*aceae)\b"),
)


def plain(markup):
    return tidy(html.unescape(re.sub(r"<[^>]+>", " ", markup or "")))


def maker(markup):
    """The photographer's name, without e-mail addresses, camera details and remarks."""
    name = plain(markup)
    if name.lower().startswith("fir0002"):
        return "Fir0002/Flagstaffotos"
    name = re.sub(r"[<(\[,-]*\s*(?:\be-?mail\b|\bmail\b)?:?\s*[\w.+-]+\s*(?:@|\(at\)|\[at\]|\s(?:at|AT)\s)\s*(?!\w+\.wiki)[\w-]+(?:\.[\w-]+)+\s*[>)\]]*", " ", name)
    name = re.split(r"[\s.,(]*(?:Please report|I'd appreciate|I would appreciate|Feel free|You are free|You must credit|This file is|If you use|If you are using|Contact e-?mail|Other photos|Canon |Nikon )", name)[0]
    name = re.sub(r"\(\s+", "(", re.sub(r"\s+([),.;:\]])", r"\1", name)).replace(" -->", " /")
    if name.count("(") + name.count("[") > name.count(")") + name.count("]"):
        name = re.sub(r"\s*[\[(][^\[(]*$", "", name)
    return tidy(name.replace("()", "")).strip(" -,;:<>/")[:160]


def credit(file, credits):
    """Photographer, licence, its address and the width. None if the picture cannot be shown with a proper credit."""
    c = credits.get(file) or credits.get(file.replace("_", " ")) or {}
    licence, name = c.get("LicenseShortName", ""), maker(c.get("Artist"))
    if not licence or not re.search(r"\.(jpe?g|png|webp|gif)$", file, re.I) or not name and not re.match(r"public domain|cc0|pd\b|no restrictions", licence, re.I):
        return None
    return name, licence, c.get("LicenseUrl", ""), str(c.get("w") or "")


def living(taxa_path, credits_path):
    taxa, credits = json.load(open(taxa_path, encoding="utf8")), json.load(open(credits_path, encoding="utf8"))

    def group(about):
        return next((k for k, rx in GROUPS if re.search(rx, about, re.I)), None)
    genus = {}
    for x in taxa:
        if group(x.get("d", "")):
            genus.setdefault(x["sci"].split()[0], group(x["d"]))

    def lines():
        kinds, pictures = {}, 0
        for x in sorted(taxa, key=lambda x: int(x["t"].rsplit("Q", 1)[1])):
            # 'கைமேரா (பேரினம்)' is 'chimaera (genus)': the remark is for telling pages apart, not part of the name.
            names = [re.sub(r"\s*\([^()]*\)$", "", tidy(n)) for n in [x["ta"], *x.get("also", [])]]
            names = list(dict.fromkeys(n for n in names if TAMIL.search(n)))
            # A few entries are not living things at all, so the scientific name must look like one.
            if not names or not TAMIL.search(x["ta"]) or not re.match(r"[×A-Za-z][a-z]", x["sci"]) or re.search(r"entrepreneur|short story|tea shop", x.get("d", "")) or x["ta"] == "டீக்கடை":
                continue
            tamil, sci = names[0], tidy(x["sci"]).replace("Canis familiarus domesticus", "Canis lupus familiaris")
            english = tidy(x.get("en", ""))
            kind = group(x.get("d", "")) or genus.get(sci.split()[0], "other")  # or the same as its relatives
            kinds[kind] = kinds.get(kind, 0) + 1
            file = urllib.parse.unquote(x["img"].rsplit("/", 1)[1]) if x.get("img") else ""
            shown = credit(file, credits)
            pictures += bool(shown)
            yield tsv(x["t"].rsplit("/", 1)[1], tamil, "" if english.lower() == sci.lower() else english, sci, kind, x.get("d", ""),
                      file if shown else "", *(shown or [""] * 4), "; ".join(names[1:]))
        print("  kinds:", kinds, "with a picture:", pictures)
    write_gz("living_things.tsv.gz", lines())


# Left out after looking through the list: nudity, injuries and suffering, a picture of one religion for a general word,
# disputed politics, private people, and pictures that do not show the word.
NOT_HELPFUL = set("""desire|sin|liberty|envy|starvation|wound|fat|birth|life|god|hell|soul|dream|violence|friendship|laughter|sweat|darkness|revolution|navel|umbilical cord
    |mouth|hair|farmer|information|pronunciation|metal|circle|wonder|drama|university|umma|mazhanadu|kilinochchi|spleen""".replace("\n    ", "").split("|"))


def pictures(list_path, credits_path):
    """Pictures for everyday words, from the Wikidata items behind Tamil Wikipedia pages with the same title."""
    credits = json.load(open(credits_path, encoding="utf8"))

    def lines():
        for x in json.load(open(list_path, encoding="utf8")):
            shown = credit(x["img"], credits)
            if x["key"] and x["key"] not in NOT_HELPFUL and shown:
                yield tsv(x["ta"], x["key"], x["img"], *shown)
    write_gz("word_pictures.tsv.gz", lines())


def recordings(list_path, credits_path):
    credits = json.load(open(credits_path, encoding="utf8"))
    by_speaker = {}
    for file, c in credits.items():
        m = re.match(r"LL-Q\d+ \(tam\)-(.+?)-", file.replace("_", " "))
        if m and c.get("LicenseShortName"):
            by_speaker[m.group(1)] = (c["LicenseShortName"], c.get("LicenseUrl", ""))

    def lines():
        for file in open(list_path, encoding="utf8").read().split("\n"):
            m = re.match(r"LL-Q\d+ \(tam\)-(.+?)-(.+)\.\w+$", file)
            if m and TAMIL.search(m.group(2)) and m.group(1) in by_speaker:
                yield tsv(tidy(m.group(2)), file, m.group(1), *by_speaker[m.group(1)])
        print("  speakers:", len(by_speaker))
    write_gz("recordings.tsv.gz", lines())


def common(path):
    """How often each word is used, so everyday words come before rare and poetic ones."""
    def lines():
        for line in open(path, encoding="utf8"):
            word, _, count = line.strip().rpartition(" ")
            if TAMIL.search(word) and int(count) > 1:
                yield tsv(tidy(word), count)
    write_gz("common_words.tsv.gz", lines())


def usual(path):
    """Which of the general words is the usual translation of an English word: 'sun' is சூரியன், not எல்."""
    known = {json.loads(line)["t"] for line in gzip.open(os.path.join(DATA, "general_words.jsonl.gz"), "rt", encoding="utf8")}

    def lines():
        for title, text in english_pages(path):
            found = parse_page(text, everything=True) or parse_page(re.sub(r"==\s*தமிழ்\s*==", "", text), everything=True)
            word = next((t for _, row in found for t in row if t in known), None)
            if word and len(title) < 30:
                yield tsv(title.lower(), word)
    write_gz("usual_translations.tsv.gz", lines())


if __name__ == "__main__":
    jobs = {f.__name__: f for f in (common, usual, general, subjects, medical, industrial, technology, living, recordings, pictures)}
    if len(sys.argv) < 3 or sys.argv[1] not in jobs:
        sys.exit(__doc__)
    os.makedirs(DATA, exist_ok=True)
    jobs[sys.argv[1]](*sys.argv[2:])
