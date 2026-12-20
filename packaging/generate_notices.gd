extends SceneTree
## Run from the project root using the official Godot version shipped with Grove.
## --check is read-only. --write explicitly refreshes the generated sidecar.
const OUTPUT = "res://THIRD_PARTY_NOTICES.txt"
const ENGINE_REV = "6b1d9928daae3867beddb1110a99468b4b09cf34"
const MIT_SHA = "f68d8051bf17e0bdc24397414d32ac045a6a167fb9b9bb916aad7b242e1934b1"
const WORDNET_SHA = "5d6a235d57cc076574f81156ff7211c5dff22914219994ffa29f6fd1c30feeb7"
const RULE = "========================================================================"
const INTRO = """GROVE AND THIRD-PARTY NOTICES

Each notice applies to its named component. This file covers both Grove
Studio and games using its runtime. Some components are used only in the
editor or on particular platforms. These notices do not set a license
for a creator's original game content."""

const WORDNET = """The optional tools/semantic/index.txt is derived from WordNet 3.1.
George A. Miller (1995). WordNet: A Lexical Database for English.
Communications of the ACM, 38(11), 39–41.
https://wordnet.princeton.edu/"""

const SYNTH = """Where present, Grove's example dialogue recordings and timing tracks
were produced with FFmpeg and Carnegie Mellon University's Flite speech
synthesizer. The recordings and timing data are separate from the tools,
voice models and libraries used to prepare them.
https://github.com/festvox/flite
https://ffmpeg.org/"""

# At this revision the upstream COPYRIGHT.txt record for the pitch shift
# effect lacks a Comment field, so Godot omits it from get_copyright_info().
const PITCH_SHIFT = """Files: servers/audio/effects/audio_effect_pitch_shift.cpp
Copyright: 2014-present Godot Engine contributors
 2007-2014 Juan Linietsky, Ariel Manzur
 1999-2015 Stephan M. Bernsee <s.bernsee [AT] zynaptiq [DOT] com>
License: Expat and WOL"""

const ACKNOWLEDGMENTS = """This software is based in part on the work of the Independent JPEG Group.

Portions of this software are copyright © 1996-2026 The FreeType Project
(https://freetype.org). All rights reserved.

The Godot Engine logo, where present, is by Andrea Calabró (2017).
It is provided under Creative Commons Attribution 4.0 International.
https://creativecommons.org/licenses/by/4.0/
%s

The CA certificate bundle is available under the Mozilla Public License 2.0.
The exact source file is available without charge at the address below."""

func read_file(path: String) -> String:
	return FileAccess.get_file_as_string(path).replace("\r\n", "\n")

func section(label: String) -> String:
	return "\n\n" + RULE + "\n" + label + "\n" + RULE + "\n\n"

func render() -> String:
	var version = Engine.get_version_info()
	var credits = Engine.get_copyright_info()
	var licenses = Engine.get_license_info()
	var engine_text = Engine.get_license_text()
	var grove = read_file("res://LICENSE")
	var wordnet = read_file("res://tools/semantic/LICENSE.txt")
	if grove.sha256_text() != MIT_SHA or wordnet.sha256_text() != WORDNET_SHA:
		printerr("Review the Grove and WordNet license files before packaging.")
		return ""
	if version.hash != ENGINE_REV or version.build != "official" or credits.size() != 104 or licenses.size() != 19 or engine_text.is_empty():
		printerr("Expected official Godot 4.8 stable at ", ENGINE_REV, ". Review notices when changing engines.")
		return ""
	var source = "https://github.com/godotengine/godot/blob/" + version.hash + "/"
	var result = INTRO + section("Grove editor and runtime") + grove.strip_edges()
	result += section("WordNet 3.1 | Studio semantic index only")
	result += WORDNET + "\n\n" + wordnet.strip_edges()
	result += section("Speech preparation | sample recordings") + SYNTH
	result += section("Godot Engine " + version.string + " | MIT License")
	result += "https://godotengine.org/license/\n" + source + "AUTHORS.md\n\n" + engine_text.strip_edges()
	result += section("Godot acknowledgments") + ACKNOWLEDGMENTS % (source.replace("/blob/", "/tree/") + "misc/logo/")
	result += "\n" + source + "thirdparty/certs/ca-bundle.crt"
	result += section("Godot copyright and license inventory")
	result += "Source revision " + version.hash + "\n" + source + "COPYRIGHT.txt"
	var parts = 0
	for component in credits:
		for part in component.parts:
			parts += 1
			result += "\n\nComponent: " + component.name
			result += "\nFiles: " + "\n       ".join(part.files)
			result += "\nCopyright: " + "\n           ".join(part.copyright)
			result += "\nLicense: " + part.license
			for token in part.license.split(" "):
				if token not in ["and", "or"] and token not in licenses:
					printerr("Missing license text for ", token)
					return ""
	if parts != 108:
		printerr("Review updated Godot attribution inventory.")
		return ""
	result += "\n\n" + PITCH_SHIFT
	var names = licenses.keys()
	names.sort()
	for name in names:
		# The embedded 4.8 FTL and Unicode strings encode © twice.
		var terms = licenses[name].replace("\u00c2\u00a9", "©").strip_edges()
		if terms.is_empty():
			printerr("Missing license text for ", name)
			return ""
		result += section("Godot third-party license | " + name) + terms
	return result + "\n"

func _init():
	var args = OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["--check", "--write"]:
		printerr("Specify --check or --write after the -- separator.")
		quit(2)
		return
	var expected = render()
	if not expected:
		quit(1)
		return
	if args[0] == "--write":
		var file = FileAccess.open(OUTPUT, FileAccess.WRITE)
		if not file:
			printerr("Cannot write ", OUTPUT)
			quit(1)
			return
		file.store_string(expected)
		file.close()
	if read_file(OUTPUT) != expected:
		printerr("Stale or missing ", OUTPUT, ". Review and regenerate using --write.")
		quit(1)
		return
	print("Notices verified: Grove MIT, WordNet 3.1, Godot 4.8 and 108 embedded records across 104 components plus the upstream pitch-shift notice, 19 license texts.")
	quit(0)
