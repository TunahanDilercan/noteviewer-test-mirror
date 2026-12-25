"""Finds words written in two alphabets, such as a Latin e with a grave accent in a Cyrillic word: they look right,
but search and VoiceOver read them wrong. Used by l10n_check.py and samples/heart/texts.py."""
import re
import unicodedata

# Written side by side without a space, also with Latin letters.
EAST_ASIAN = {"CJK", "HIRAGANA", "KATAKANA", "HANGUL"}
NO_ALPHABET = {"COMBINING", "ZERO", "MODIFIER", "IDEOGRAPHIC", ""}
WORD = re.compile(r"(?:[^\W\d_]|[\u0300-\u036f\u0591-\u06ed\u0900-\u0dff\u0e00-\u0e7f\u200c\u200d])+")
PLACEHOLDER = re.compile(r"%(?:\d+\$)?(?:l*[dufs]|@)")


def alphabet(letter: str) -> str:
    if unicodedata.category(letter)[0] not in "LM":
        return ""
    first = unicodedata.name(letter, "").split(" ")[0].split("-")[0]
    return "" if first in NO_ALPHABET else first


def mixed_words(text: str) -> list[str]:
    """A name in Latin letters with an ending of the language ("AIની") is right: two Latin letters or more
    in a row count as a name, a single one as a mistake."""
    found = []
    for word in WORD.findall(PLACEHOLDER.sub(" ", text)):
        runs: list[list] = []
        for letter in word:
            name = alphabet(letter)
            if not name:
                continue
            if runs and runs[-1][0] == name:
                runs[-1][1] += 1
            else:
                runs.append([name, 1])
        names = {name for name, length in runs if name != "LATIN" or length == 1}
        if len({name for name, _ in runs}) > 1 and len(names) > 1 and not names & EAST_ASIAN:
            found.append(word)
    return found


if __name__ == "__main__":
    assert mixed_words("с\u00e8") and mixed_words("p\u0430ge") and mixed_words("\u0985\u0932\u093f")
    assert not mixed_words("AI\u0aa8\u0ac7 \u12e8HTML 3D\u30e2\u30c7\u30eb caf\u00e9 \u0441\u0450 %@ %1$lld PDF\ub97c")
    print("alphabets: ok")
