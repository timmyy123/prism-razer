#!/usr/bin/env python3
"""Prints every localizable key in Sources/Prism (one per line, sorted).

Covers SwiftUI views that take a LocalizedStringKey literal, Prism's own Card / SwitchRow / FieldRow / slider / color helpers,
and String(localized:). Literals containing interpolation (numbers) are skipped.
"""
import re, glob, sys, os
root = os.path.join(os.path.dirname(__file__), "..", "Sources", "Prism")
calls = r'(?:\b(?:Text|Button|Picker|Toggle|ColorPicker|TextField|Card|SwitchRow|FieldRow|slider|color|Section)|\.help|\.navigationTitle)'
lit = r'"((?:[^"\\]|\\.)*)"'
pat = re.compile(r'(?:' + calls + r'\(\s*|String\(localized:\s*)' + lit)
keys = set()
for f in glob.glob(os.path.join(root, "*.swift")):
    if f.endswith("DeviceCatalog.swift"):
        continue
    for m in pat.finditer(open(f).read()):
        k = m.group(1)
        if "\\(" in k or not k.strip():
            continue
        keys.add(k.replace('\\"', '"').replace("\\\\", "\\"))
for k in sorted(keys, key=str.lower):
    print(k)
