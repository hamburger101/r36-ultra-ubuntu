"""On-screen keyboard logic (pure; unit-tested on the PC).

Controls: D-pad moves, A types the highlighted key, B deletes the last
character, X toggles upper case, Y toggles symbols, START = done,
SELECT = cancel. The bottom row also has SPACE / DEL / DONE keys so
everything works with the D-pad and A alone.
"""

LOWER = ["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,.-"]
SYMBOLS = ["!@#$%^&*()", "_+=[]{}\\|/", ";:\"<>?`~  ", "          "]
SPECIAL = ["ABC", "SYM", "SPACE", "DEL", "DONE"]


class Keyboard:
    def __init__(self, text="", max_len=63):
        self.text = text
        self.max_len = max_len
        self.row = 1
        self.col = 0
        self.upper = False
        self.symbols = False

    # --- layout -------------------------------------------------------
    def rows(self):
        base = SYMBOLS if self.symbols else LOWER
        if self.upper and not self.symbols:
            base = [r.upper() for r in base]
        return base

    def row_len(self, r):
        return len(SPECIAL) if r == len(LOWER) else 10

    def current(self):
        if self.row == len(LOWER):
            return SPECIAL[self.col]
        return self.rows()[self.row][self.col]

    # --- actions ------------------------------------------------------
    def move(self, drow, dcol):
        nrows = len(LOWER) + 1
        old_len = self.row_len(self.row)
        self.row = (self.row + drow) % nrows
        if drow:
            # keep roughly the same horizontal position between rows
            new_len = self.row_len(self.row)
            self.col = min(new_len - 1, self.col * new_len // old_len)
        self.col = (self.col + dcol) % self.row_len(self.row)

    def type_char(self, ch):
        if len(self.text) < self.max_len:
            self.text += ch

    def backspace(self):
        self.text = self.text[:-1]

    def press(self):
        """A pressed. Returns 'done' when DONE was chosen, else None."""
        key = self.current()
        if self.row == len(LOWER):
            if key == "ABC":
                self.symbols = False
                self.upper = not self.upper
            elif key == "SYM":
                self.symbols = not self.symbols
            elif key == "SPACE":
                self.type_char(" ")
            elif key == "DEL":
                self.backspace()
            elif key == "DONE":
                return "done"
            return None
        if key != " ":
            self.type_char(key)
        return None

    def toggle_upper(self):
        self.symbols = False
        self.upper = not self.upper

    def toggle_symbols(self):
        self.symbols = not self.symbols
