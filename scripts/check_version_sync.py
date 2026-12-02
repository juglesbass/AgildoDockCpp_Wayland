#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Valida que a versão em CMakeLists.txt coincide com empacotamento e documentação."""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent


def read_text(rel_path: str) -> str:
    return (ROOT / rel_path).read_text(encoding="utf-8")


def main() -> int:
    cmake = read_text("CMakeLists.txt")
    m = re.search(r"project\(\s*agildodock\s+VERSION\s+([0-9]+\.[0-9]+\.[0-9]+)", cmake)
    if not m:
        print("ERRO: versão não encontrada em CMakeLists.txt", file=sys.stderr)
        return 1
    version = m.group(1)

    checks = [
        ("packaging/aur/PKGBUILD", rf"^pkgver={re.escape(version)}$", re.MULTILINE),
        ("packaging/aur/.SRCINFO", rf"^\tpkgver = {re.escape(version)}$", re.MULTILINE),
        (
            "data/metainfo/org.agildosoft.agildodock.metainfo.xml",
            rf'<release\s+version="{re.escape(version)}"',
            0,
        ),
        ("CHANGELOG.md", rf"^##\s+\[{re.escape(version)}\]", re.MULTILINE),
        ("README.md", rf"Versão actual:\s+\*\*{re.escape(version)}\*\*", 0),
        ("README_PT.md", rf"Version-{re.escape(version)}-", 0),
    ]

    errors: list[str] = []
    for rel_path, pattern, flags in checks:
        text = read_text(rel_path)
        if not re.search(pattern, text, flags):
            errors.append(f"{rel_path}: esperado padrão para versão {version} ({pattern})")

    if errors:
        print(f"Divergência de versão (CMakeLists.txt = {version}):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print(f"Versão sincronizada ({version}) em todos os 6 arquivos verificados.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
