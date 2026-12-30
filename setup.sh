#!/bin/zsh
# Sets up Tamil App in one go.
#   ./setup.sh                   builds the app and installs the translator (downloads about 500 MB, once)
#   ./setup.sh --no-translator   builds the app only, downloads nothing
# It is safe to run again: it keeps what is already right. It changes nothing outside this folder and
# ~/Library/Application Support/Tamil App
set -eu
cd "$(dirname "$0")"
./build.sh
finish() { print "\nOpen it with:  open \"build/Tamil App.app\"\nTo keep it, drag it from the build folder to Applications."; exit 0 }
[[ ${1:-} == --no-translator ]] && finish

home="$HOME/Library/Application Support/Tamil App/Translator"
venv="$home/venv"
again="The dictionary already works. For the translator, run ./setup.sh again afterwards."

if [[ $(uname -m) != arm64 ]]; then
  print "\nThe translator needs a Mac with Apple silicon, so it was left out. Everything else works."; finish
fi

right_python() { "$1" -c 'import sys, venv, ensurepip; sys.exit(not (3, 12) <= sys.version_info[:2] <= (3, 15))' 2>/dev/null }
ready() { cmp -s Tools/requirements.txt "$venv/installed.txt" && "$venv/bin/python3" -c 'import ctranslate2, sentencepiece, tesserocr, PIL' 2>/dev/null }

if ! ready; then
  print "\nInstalling the translator's packages..."
  rm -rf "$venv"; mkdir -p "$home"
  python=""
  for name in python3.14 python3.13 python3.12 python3 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
    found=$(command -v "$name") && right_python "$found" && { python=$found; break; }
  done
  if [[ -n $python ]]; then "$python" -m venv "$venv"
  elif command -v uv >/dev/null; then uv venv --quiet --seed --python 3.13 "$venv"
  else
    print "The translator needs Python 3.12 or newer. Get it from https://www.python.org/downloads/ or with: brew install python"
    print "$again"; finish
  fi
  "$venv/bin/python3" -m pip install --quiet --disable-pip-version-check --only-binary :all: -r Tools/requirements.txt
  cp Tools/requirements.txt "$venv/installed.txt"
fi

print "\nGetting the translation models..."
right() { [[ -f $2 ]] && print -r -- "$1  $2" | shasum -a 256 -c - >/dev/null 2>&1 }
grep -v '^#' Tools/models.txt | while read -r sum file url; do
  target="$home/models/$file"
  if right $sum "$target"; then print "  $file: already here"; continue; fi
  mkdir -p "${target:h}"
  # A download that was cut off carries on where it stopped.
  if ! right $sum "$target.part"; then
    print "  $file"
    curl -fL --progress-bar --retry 5 --retry-delay 3 -C - -o "$target.part" "$url" || { print "The download stopped. $again"; exit 1; }
  fi
  if ! right $sum "$target.part"; then
    rm -f "$target.part"; print "$file is not the expected file, so it was deleted. $again"; exit 1
  fi
  mv -f "$target.part" "$target"
done

print "\nTesting the translator..."
print -r -- '{"id": "test", "do": "translate", "to": "ta", "text": "The water pump is working."}' \
  | "$venv/bin/python3" -I Tools/helper.py "$home/models" 2>/dev/null \
  | "$venv/bin/python3" -c 'import json, sys; r = json.loads(sys.stdin.readline()); print("  The water pump is working. →", r["text"]) if "text" in r else sys.exit("  " + r["error"])'
finish
