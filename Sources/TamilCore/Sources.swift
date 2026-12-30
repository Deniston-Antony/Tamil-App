import Foundation

/// Where the words, pictures and tools come from. Shown on the credits page and under each word.
public struct Source: Identifiable, Hashable, Sendable {
    public let key: String, name: String, use: Bilingual, licence: String, licenceURL: String, home: String
    public var id: String { key + name }

    /// The page for one word, where the source has one.
    public func link(_ page: String) -> URL? {
        let p = page.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        return switch key {
        case "enwiktionary": URL(string: "https://en.wiktionary.org/wiki/\(p)#Tamil")
        case "tawiktionary": URL(string: "https://ta.wiktionary.org/wiki/\(p)")
        case "wikidata": URL(string: "https://www.wikidata.org/wiki/\(p)")
        default: URL(string: home)
        }
    }

    private static let bySA4 = "https://creativecommons.org/licenses/by-sa/4.0/"
    private static let by4 = "https://creativecommons.org/licenses/by/4.0/", zero = "https://creativecommons.org/publicdomain/zero/1.0/"

    public static let words: [Source] = [
        Source(key: "enwiktionary", name: "English Wiktionary (via kaikki.org)", use: Bilingual("அன்றாடச் சொற்கள், வினை வடிவங்கள், பால், வட்டாரக் குறிப்புகள்", "Everyday words, verb forms, gender and regional labels. Extracted with Wiktextract by Tatu Ylonen."), licence: "CC BY-SA 4.0", licenceURL: bySA4, home: "https://kaikki.org/dictionary/Tamil/"),
        Source(key: "tawiktionary", name: "Tamil Wiktionary · தமிழ் விக்சனரி", use: Bilingual("பொறியியல், மருத்துவம், அறிவியல் கலைச்சொற்கள்", "Engineering, medical and other subject terms, many of them given by Tamil Virtual Academy (தமிழ் இணையக் கல்விக்கழகம்)."), licence: "CC BY-SA 4.0", licenceURL: bySA4, home: "https://ta.wiktionary.org/"),
        Source(key: "mustafa-medical", name: "மருத்துவ களஞ்சியப் பேரகராதி, Manavai Mustafa", use: Bilingual("விளக்கத்துடன் மருத்துவச் சொற்கள்", "Medical terms with explanations, from Tamil Wikisource."), licence: "CC0", licenceURL: zero, home: "https://ta.wikisource.org/wiki/மருத்துவ_களஞ்சியப்_பேரகராதி"),
        Source(key: "mustafa-technology", name: "அறிவியல், தொழில்நுட்ப கலைச்சொல் களஞ்சிய அகராதி, Manavai Mustafa", use: Bilingual("விளக்கத்துடன் பொறியியல், தொழில்நுட்பச் சொற்கள்", "Engineering and technology terms with explanations, from Tamil Wikisource."), licence: "CC0", licenceURL: zero, home: "https://ta.wikisource.org/wiki/அறிவியல்,_தொழில்நுட்ப_கலைச்சொல்_களஞ்சிய_அகராதி"),
        Source(key: "mustafa-science", name: "அறிவியல் கலைச்சொல் களஞ்சியம், Manavai Mustafa", use: Bilingual("கூடுதல் அறிவியல் சொற்கள்", "More science terms with explanations, from Tamil Wikisource."), licence: "CC0", licenceURL: zero, home: "https://ta.wikisource.org/wiki/அறிவியல்_கலைச்சொல்_களஞ்சியம்"),
        Source(key: "tn-industrial", name: "பொதுக் கைத்தொழில் சிறப்புச் சொற்கள் அகராதி", use: Bilingual("கைத்தொழில் சொற்கள்", "Industrial terms from a Tamil Nadu government glossary, from Tamil Wikisource."), licence: "CC0", licenceURL: zero, home: "https://ta.wikisource.org/wiki/பொதுக்_கைத்தொழில்_சிறப்புச்_சொற்கள்_அகராதி"),
        Source(key: "wikidata", name: "Wikidata", use: Bilingual("விலங்கு, தாவரங்களின் தமிழ்ப் பெயர், அறிவியல் பெயர், படங்களின் பட்டியல்", "Tamil and scientific names of animals and plants, and which picture belongs to which word."), licence: "CC0", licenceURL: zero, home: "https://www.wikidata.org/"),
        Source(key: "frequency", name: "FrequencyWords by Hermit Dave (OpenSubtitles)", use: Bilingual("அதிகம் பயன்படும் சொற்களை முதலில் காட்ட", "How common a word is, so everyday words come first."), licence: "CC BY-SA 4.0", licenceURL: bySA4, home: "https://github.com/hermitdave/FrequencyWords"),
        Source(key: "starter", name: "Tamil App draft list", use: Bilingual("ஆண், பெண் சொல் இணைகள் (வரைவு)", "Male and female word pairs, drafted for this app. Please check them."), licence: "CC0", licenceURL: zero, home: ""),
        Source(key: "you", name: "Added in this app", use: Bilingual("இந்தச் செயலியில் சேர்த்த சொற்கள்", "Words added on this Mac. They stay on this Mac."), licence: "yours", licenceURL: "", home: ""),
    ]
    public static let media: [Source] = [
        Source(key: "commons", name: "Wikimedia Commons", use: Bilingual("படங்கள்", "Pictures. The photographer and licence are shown under each one."), licence: "per picture", licenceURL: "https://commons.wikimedia.org/wiki/Commons:Licensing", home: "https://commons.wikimedia.org/"),
        Source(key: "lingualibre", name: "Lingua Libre", use: Bilingual("மனிதக் குரல் பதிவுகள்", "Words spoken by volunteers. The speaker and licence are shown with each one."), licence: "per recording", licenceURL: "https://commons.wikimedia.org/wiki/Commons:Licensing", home: "https://lingualibre.org/"),
        Source(key: "gbif", name: "GBIF Backbone Taxonomy", use: Bilingual("அறிவியல் பெயர்களைச் சரிபார்க்க", "Checks scientific names when an author asks."), licence: "CC BY 4.0", licenceURL: by4, home: "https://www.gbif.org/"),
    ]
    public static let tools: [Source] = [
        Source(key: "indictrans2", name: "IndicTrans2 by AI4Bharat, IIT Madras", use: Bilingual("தமிழ், ஆங்கில மொழிபெயர்ப்பு", "Translation between Tamil and English."), licence: "MIT", licenceURL: "https://github.com/AI4Bharat/IndicTrans2/blob/main/LICENSE", home: "https://github.com/AI4Bharat/IndicTrans2"),
        Source(key: "models", name: "CTranslate2 copies of IndicTrans2 by zaidwhys and manasdutta04", use: Bilingual("மடிக்கணினிக்கு ஏற்ற சிறிய மாதிரிகள்", "Smaller versions of the models that suit a laptop."), licence: "MIT", licenceURL: "https://huggingface.co/zaidwhys/indictrans2-en-indic-dist-200M-ct2-int8", home: "https://huggingface.co/manasdutta04/indictrans2-indic-en-dist-200M-ct2"),
        Source(key: "ctranslate2", name: "CTranslate2 by OpenNMT", use: Bilingual("மாதிரிகளை இயக்க", "Runs the translation models."), licence: "MIT", licenceURL: "https://github.com/OpenNMT/CTranslate2/blob/master/LICENSE", home: "https://github.com/OpenNMT/CTranslate2"),
        Source(key: "sentencepiece", name: "SentencePiece by Google", use: Bilingual("சொற்களைப் பிரிக்க", "Splits text into pieces for the models."), licence: "Apache 2.0", licenceURL: "https://www.apache.org/licenses/LICENSE-2.0", home: "https://github.com/google/sentencepiece"),
        Source(key: "tesseract", name: "Tesseract OCR and its Tamil data", use: Bilingual("படத்திலுள்ள தமிழை வாசிக்க", "Reads Tamil text in pictures."), licence: "Apache 2.0", licenceURL: "https://www.apache.org/licenses/LICENSE-2.0", home: "https://github.com/tesseract-ocr/tesseract"),
        Source(key: "tesserocr", name: "tesserocr and Pillow", use: Bilingual("படங்களைத் திறந்து வாசிக்க", "Open pictures and pass them to Tesseract."), licence: "MIT and MIT-CMU", licenceURL: "https://github.com/sirfz/tesserocr/blob/master/LICENSE", home: "https://github.com/sirfz/tesserocr"),
        Source(key: "numpy", name: "NumPy and PyYAML", use: Bilingual("CTranslate2-க்குத் தேவையானவை", "Needed by CTranslate2."), licence: "BSD-3-Clause and MIT", licenceURL: "https://github.com/numpy/numpy/blob/main/LICENSE.txt", home: "https://numpy.org/"),
        Source(key: "apple", name: "macOS", use: Bilingual("தமிழ்க் குரல், ஆங்கில எழுத்து வாசிப்பு, கையொப்பம்", "Tamil voice, reading English text in pictures, and digital signatures."), licence: "part of macOS", licenceURL: "", home: ""),
    ]
    public static let all = words + media + tools
}
