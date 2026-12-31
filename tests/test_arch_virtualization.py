"""Exercise the Arch virtualization menu without installing packages or using root."""

from pathlib import Path
import subprocess
import tempfile
import unittest


TABS = Path(__file__).resolve().parents[1] / "core/tabs"
SCRIPT = TABS / "system-setup/arch/virtualization.sh"
PACKAGES = {
    "1": "qemu-desktop",
    "2": "qemu-emulators-full swtpm",
    "3": "libvirt dmidecode dnsmasq iptables-nft",
    "4": "virt-manager",
}
PACKAGES["5"] = " ".join(PACKAGES.values())

# Keep the real menu reader. Record privileged commands without executing them.
MOCKS = r"""
checkEnv() {
    PACKAGER=pacman
    ESCALATION_TOOL=record
}
record() {
    printf '%s\n' "$*" >> commands
    case "$*" in
        pacman\ *\ virt-manager*)
            if [ "$PACMAN_STATUS" != 0 ]; then
                printf '%s\n' 'could not satisfy dependencies' >&2
                return "$PACMAN_STATUS"
            fi
            ;;
    esac
}
systemctl() { return 1; }
grep() { return 1; }
"""


class ArchVirtualization(unittest.TestCase):
    def run_menu(self, choice, status=0, distro="arch"):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            cwd = root / "system-setup/arch"
            cwd.mkdir(parents=True)
            (root / "common-script.sh").write_text(
                (TABS / "common-script.sh").read_text() + MOCKS
            )
            result = subprocess.run(
                ["/bin/sh", "-e", SCRIPT],
                cwd=cwd,
                input=choice + "\n",
                env={
                    "PATH": str(root),
                    "USER": "tester",
                    "DTYPE": distro,
                    "PACMAN_STATUS": str(status),
                },
                text=True,
                capture_output=True,
            )
            log = cwd / "commands"
            return result, log.read_text().splitlines() if log.exists() else []

    def test_selection_is_one_transaction_before_configuration(self):
        for choice, packages in PACKAGES.items():
            with self.subTest(choice=choice):
                result, commands = self.run_menu(choice)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(commands[0], f"pacman -S --needed --noconfirm {packages}")
                self.assertFalse(any(c.startswith("pacman ") for c in commands[1:]))
                self.assertEqual(
                    "virsh net-autostart default" in commands, choice in ("3", "5")
                )
                if choice in ("2", "4"):
                    self.assertEqual(len(commands), 1)

    def test_dependency_failure_stops_before_configuration(self):
        cases = (("4", "arch", "full system upgrade"), ("5", "omarchy", "omarchy update"))
        for choice, distro, hint in cases:
            with self.subTest(choice=choice):
                result, commands = self.run_menu(choice, 42, distro)
                self.assertEqual(result.returncode, 42)
                self.assertIn("could not satisfy dependencies", result.stderr)
                self.assertIn(hint, result.stderr)
                self.assertEqual(
                    commands, [f"pacman -S --needed --noconfirm {PACKAGES[choice]}"]
                )

    def test_invalid_choice_does_nothing(self):
        result, commands = self.run_menu("6")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(commands, [])
