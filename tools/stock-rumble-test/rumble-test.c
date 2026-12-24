/* R36 Ultra, ORIGINAL system only: play rumble through the stock gamepad driver
 * three times and report which GPIO pins follow it. GPIO registers are only read.
 * Build: aarch64-linux-gnu-gcc -static -O2 -Wall -o rumble-test rumble-test.c */
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

static const off_t bank[4] = { 0xff040000, 0xff250000, 0xff260000, 0xff270000 };
static volatile uint32_t *reg[4];

static void snap(uint32_t *v)		/* pin levels of GPIO0..3 */
{
	for (int b = 0; b < 4; b++)
		v[b] = reg[b] ? reg[b][0x50 / 4] : 0;
}

static void say(const char *a, const char *b)
{
	FILE *t = fopen("/dev/tty0", "w");
	if (t) {
		fprintf(t, "\033c\n\n\n   %s\n\n   %s\n", a, b);
		fclose(t);
	}
}

int main(void)
{
	char path[32], name[64];
	int fd = -1, mem, r;
	/* pins high in every sample of a phase / low in every sample of it */
	uint32_t onhi[4], onlo[4], offhi[4], offlo[4], v[4];

	for (int i = 0; i < 16; i++) {
		snprintf(path, sizeof(path), "/dev/input/event%d", i);
		fd = open(path, O_RDWR);
		if (fd < 0)
			continue;
		memset(name, 0, sizeof(name));
		ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name);
		if (!strcmp(name, "gamepad"))
			break;
		close(fd);
		fd = -1;
	}
	printf("gamepad: %s\n", fd < 0 ? "NOT FOUND" : path);
	if (fd < 0)
		return 1;

	mem = open("/dev/mem", O_RDONLY | O_SYNC);
	printf("/dev/mem: %s\n", mem < 0 ? strerror(errno) : "ok");
	for (int b = 0; mem >= 0 && b < 4; b++) {
		void *p = mmap(NULL, 4096, PROT_READ, MAP_SHARED, mem, bank[b]);
		reg[b] = p == MAP_FAILED ? NULL : p;
		if (reg[b])
			printf("GPIO%d out=%08x dir=%08x level=%08x\n", b, reg[b][0], reg[b][1], reg[b][0x50 / 4]);
	}

	struct ff_effect e = { .type = FF_RUMBLE, .id = -1, .replay = { .length = 2000 } };
	e.u.rumble.strong_magnitude = 0xffff;
	e.u.rumble.weak_magnitude = 0xffff;
	r = ioctl(fd, EVIOCSFF, &e);
	printf("rumble upload: %s (id %d)\n", r < 0 ? strerror(errno) : "ok", e.id);
	if (r < 0)
		return 1;

	memset(onhi, 0xff, sizeof(v)); memset(onlo, 0xff, sizeof(v));
	memset(offhi, 0xff, sizeof(v)); memset(offlo, 0xff, sizeof(v));
	for (int i = 0; i < 6; i++) {
		int on = i & 1;
		struct input_event ev = { .type = EV_FF, .code = e.id, .value = on };
		say(on ? "VIBRATION IS ON NOW" : "Vibration is off", on ? "Do you feel or hear it?" : "Wait... (do not press anything)");
		if (write(fd, &ev, sizeof(ev)) != sizeof(ev))
			printf("play %d: %s\n", on, strerror(errno));
		usleep(300000);
		for (int n = 0; n < 150; n++, usleep(10000)) {
			snap(v);
			for (int b = 0; b < 4; b++) {
				if (on) { onhi[b] &= v[b]; onlo[b] &= ~v[b]; }
				else { offhi[b] &= v[b]; offlo[b] &= ~v[b]; }
			}
		}
		printf("%s: %08x %08x %08x %08x\n", on ? "on " : "off", v[0], v[1], v[2], v[3]);
	}
	for (int b = 0; b < 4; b++)
		for (int p = 0; p < 32 && reg[b]; p++) {
			int always_off_low = offlo[b] >> p & 1, always_off_high = offhi[b] >> p & 1;
			if (always_off_low && !(onlo[b] >> p & 1))
				printf("FOLLOWS RUMBLE: GPIO%d_%c%d goes HIGH%s\n", b, 'A' + p / 8, p % 8, onhi[b] >> p & 1 ? "" : " (pulsing)");
			if (always_off_high && !(onhi[b] >> p & 1))
				printf("FOLLOWS RUMBLE: GPIO%d_%c%d goes LOW%s\n", b, 'A' + p / 8, p % 8, onlo[b] >> p & 1 ? "" : " (pulsing)");
		}
	ioctl(fd, EVIOCRMFF, e.id);
	say("Done - thank you!", "Returning to the menu");
	printf("done\n");
	return 0;
}
