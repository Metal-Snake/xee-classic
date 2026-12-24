#!/usr/bin/env python3
"""Writes THIRD-PARTY-LICENSES.md from the licence texts of the code Xee Classic ships.

The texts are read from the bundled sources (Vendor/, External Sources/, Licenses/), so
after updating a library, run this script again and commit the result:

    python3 scripts/make-third-party-licenses.py

The app bundle contains the file as well, so that the notices travel with the binary,
as the BSD, IJG and LGPL licences require.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(relative_path):
    return (ROOT / relative_path).read_text(encoding='utf-8', errors='replace').strip()


def comment_block(relative_path, first_line, last_line):
    """The licence comment at the top of a source file, without comment markers."""
    lines = read(relative_path).splitlines()[first_line - 1:last_line]
    return '\n'.join(re.sub(r'^\s*(//|/\*|\*/|\*)\s?', '', line).rstrip() for line in lines).strip()


def ijg_legal_issues():
    """The "LEGAL ISSUES" section of README.ijg, which holds the IJG licence."""
    text = read('Vendor/libjpeg-turbo/README.ijg')
    start = text.index('LEGAL ISSUES\n============')
    end = text.index('\nREFERENCES\n==========', start)
    return text[start:end].strip()


def fenced(text):
    return '```\n' + text + '\n```'


sections = [
    ('libjpeg-turbo', 'Reads JPEG images and rotates and crops them losslessly.',
     'This software is based in part on the work of the Independent JPEG Group.\n\n'
     + fenced(read('Vendor/libjpeg-turbo/LICENSE.md')) + '\n\n' + fenced(ijg_legal_issues())),
    ('libpng', 'Reads PNG images.', fenced(read('Vendor/libpng/LICENSE'))),
    ('giflib', 'Reads GIF images.', fenced(read('Vendor/giflib/COPYING'))),
    ('KFTypeSelectTableView', 'Keyboard navigation in lists.',
     fenced(comment_block('External Sources/KFTypeSelectTableView.h', 12, 40))),
    ('XADMaster', 'Opens images inside archives. Licensed under the GNU Lesser General Public '
     'License 2.1, included as a separate framework (XADMaster.framework) that can be '
     'replaced. Built from https://github.com/Metal-Snake/XADMaster (branch xee, commit 01532d0), '
     'which is based on https://github.com/shunnag/XADMaster, a fork of '
     'https://github.com/MacPaw/XADMaster.',
     'The full licence text is in LGPL-2.1.txt next to this file.'),
    ('Zstandard', 'Unpacks files in archives; part of XADMaster.framework.', fenced(read('Licenses/zstd.txt'))),
    ('UniversalDetector', 'Detects the text encoding of file names in archives. Based on '
     "Mozilla's universalchardet (MPL 1.1 / GPL 2.0 / LGPL 2.1), used here under the GNU "
     'Lesser General Public License 2.1, included as a separate framework '
     '(UniversalDetector.framework) that can be replaced. Built from '
     'https://github.com/shunnag/universal-detector (branch cooviewer-modernization, commit '
     'a857fc6, a fork of https://github.com/MacPaw/universal-detector).',
     'The full licence text is in LGPL-2.1.txt next to this file.'),
]

output = ['# Third-party licences', '',
          'Xee Classic contains the following code by other authors. Xee Classic itself is '
          'covered by LICENSE.', '']
for name, purpose, body in sections:
    output += [f'## {name}', '', purpose, '', body, '']
(ROOT / 'Licenses' / 'THIRD-PARTY-LICENSES.md').write_text('\n'.join(output), encoding='utf-8')
print('wrote Licenses/THIRD-PARTY-LICENSES.md')
