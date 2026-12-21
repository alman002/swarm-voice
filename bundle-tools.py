#!/usr/bin/env python3
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


def output(*args):
    return subprocess.check_output(args, text=True)


def main(app):
    contents = app / "Contents"
    if not (contents / "Info.plist").is_file():
        raise ValueError(f"Build the app before bundling tools: {app}")
    prefix = Path(output("brew", "--prefix").strip())
    cellar = Path(output("brew", "--cellar").strip()).resolve()
    helpers = contents / "Helpers"
    frameworks = contents / "Frameworks"
    licenses = contents / "Resources" / "ThirdPartyLicenses"
    for directory in (helpers, frameworks, licenses):
        directory.mkdir(parents=True, exist_ok=True)

    ggml = Path(output("brew", "--prefix", "ggml").strip()) / "libexec"
    plugins = sorted(ggml.glob("libggml-*.so"))
    if not (ggml / "libggml-metal.so").is_file() or not any(
        path.name.startswith("libggml-cpu") for path in plugins
    ):
        raise ValueError("The ggml installation must provide Metal and CPU backends.")

    copied = {}

    def bundle(path, destination):
        source = path.resolve(strict=True)
        formula, version = source.relative_to(cellar).parts[:2]
        if destination in copied:
            if copied[destination] != source:
                raise ValueError(f"Conflicting libraries for {destination.name}: {source}")
            return
        copied[destination] = source
        if output("lipo", "-archs", str(source)).strip() != "arm64":
            raise ValueError(f"Expected a thin arm64 Homebrew binary: {source}")

        commands = output("otool", "-l", str(source))
        rpaths = re.findall(r"^\s*path (.+) \(offset \d+\)$", commands, re.M)
        install_ids = output("otool", "-D", str(source)).splitlines()[1:]
        changes = []
        if install_ids:
            changes += ["-id", f"@rpath/{destination.name}"]
        for rpath in dict.fromkeys(rpaths):
            changes += ["-delete_rpath", rpath]
        for dependency in output("otool", "-L", str(source)).splitlines()[1:]:
            dependency = dependency.strip().split(" (compatibility version ", 1)[0]
            if dependency in install_ids or dependency.startswith(("/usr/lib/", "/System/Library/")):
                continue
            if dependency.startswith("@rpath/"):
                candidates = [
                    Path(rpath.replace("@loader_path", str(source.parent)))
                    / dependency.removeprefix("@rpath/")
                    for rpath in rpaths
                ]
                library = next((candidate for candidate in candidates if candidate.is_file()), None)
            else:
                library = Path(dependency.replace("@loader_path", str(source.parent)))
            if library is None or not library.is_file() or not library.is_absolute():
                raise ValueError(f"Cannot resolve {dependency} from {source}")
            bundled = frameworks / library.name
            bundle(library, bundled)
            changes += ["-change", dependency, f"@loader_path/{os.path.relpath(bundled, destination.parent)}"]

        shutil.copyfile(source, destination)
        destination.chmod(0o755)
        if changes:
            subprocess.run(["install_name_tool", *changes, str(destination)], check=True)

        if formula == "ggml" and source.name.startswith("libggml."):
            # ggml searches the executable's directory after this baked-in Homebrew path.
            data = destination.read_bytes()
            baked_path = str(ggml.resolve()).encode() + b"\0"
            destination.write_bytes(data.replace(baked_path, b"\0" * len(baked_path)))
        subprocess.run(["codesign", "--force", "--sign", "-", str(destination)], check=True)
        subprocess.run(["codesign", "--verify", "--strict", str(destination)], check=True)

        package = cellar / formula / version
        notices = [path for path in package.iterdir() if path.is_file() and
                   path.name.upper().startswith(("LICENSE", "COPYING", "NOTICE"))]
        if not notices:
            raise ValueError(f"No license found for {formula} {version}")
        for notice in notices:
            shutil.copyfile(notice, licenses / f"{formula}-{version}-{notice.name}")

    for tool in ("whisper-cli", "llama-completion"):
        bundle(prefix / "bin" / tool, helpers / tool)
    for plugin in plugins:
        bundle(plugin, helpers / plugin.name)

    for binary in copied:
        install_ids = output("otool", "-D", str(binary)).splitlines()[1:]
        for line in output("otool", "-L", str(binary)).splitlines()[1:]:
            link = line.strip().split(" (compatibility version ", 1)[0]
            if link in install_ids or link.startswith(("/usr/lib/", "/System/Library/")):
                continue
            if not link.startswith("@loader_path/") or (
                binary.parent / link.removeprefix("@loader_path/")
            ).resolve() not in copied:
                raise ValueError(f"Unbundled dependency in {binary}: {link}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 bundle-tools.py PATH_TO_APP")
    try:
        main(Path(sys.argv[1]).resolve())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Could not bundle the inference tools: {error}")
