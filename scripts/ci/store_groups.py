#!/usr/bin/env python3
"""Prints the languages of store_languages.txt as groups for the jobs of pictures.yml."""
import json
import pathlib

SIZE = 4  # A language takes 9 minutes, and a job may take 90.
lines = pathlib.Path(__file__).with_name("store_languages.txt").read_text(encoding="utf-8").splitlines()
languages = [word for line in lines if not line.startswith("#") for word in line.split()]
groups = [" ".join(languages[i : i + SIZE]) for i in range(0, len(languages), SIZE)]
print("groups=" + json.dumps(groups))
