"""Input sanitization shared by request schemas."""

import re

_CONTROL_CHARS = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


def clean_text(value: str) -> str:
    """Strip surrounding whitespace and remove control characters.

    Newlines/tabs inside the text are preserved; other C0/C1-style control
    characters are removed so they cannot smuggle invisible content into
    prompts or logs.
    """
    return _CONTROL_CHARS.sub("", value).strip()
