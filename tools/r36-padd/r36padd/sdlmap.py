"""Print the SDL_GAMECONTROLLERCONFIG line for the built-in gamepad
(used by /etc/xprofile when the desktop starts). Prints nothing if the
gamepad is not found."""
import glob

from . import mapping as M


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def main():
    for dev in glob.glob("/sys/class/input/input*"):
        name = read(f"{dev}/name")
        if "Gamepad" in name and "R36" in name:
            ids = [int(read(f"{dev}/id/{k}") or "0", 16) for k in ("bustype", "vendor", "product", "version")]
            print(M.sdl_mapping(M.sdl_guid(*ids, name), name))
            return


if __name__ == "__main__":
    main()
