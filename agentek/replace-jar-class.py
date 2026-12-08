#!/usr/bin/env python3
"""Копирует jar, заменяя ровно один class-файл: replace-jar-class.py <src.jar> <classes-dir> <class-path> <dst.jar>."""
import pathlib
import sys
import zipfile

source, classes, class_path, destination = sys.argv[1:]
new_class = (pathlib.Path(classes) / class_path).read_bytes()
with zipfile.ZipFile(source) as src, zipfile.ZipFile(destination, "w") as dst:
    if src.namelist().count(class_path) != 1:
        sys.exit(f"Expected exactly one {class_path} in {source}")
    for item in src.infolist():
        dst.writestr(item, new_class if item.filename == class_path else src.read(item))
