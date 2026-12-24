/* R36 Ultra, ORIGINAL system only: while its own gamepad driver polls the sticks,
 * record what it reports, and which ADC channel it converts at which GPIO2 pin state.
 * GPIO and ADC registers are only read (mapped read-only).
 * Build: aarch64-linux-gnu-gcc -static -O2 -Wall -o stick-probe stick-probe.c */
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

/* GPIO2 outputs the original driver owns, as in its device tree */
static const struct { int bit; const char *name; } pin[6] = {
	{ 11, "B3" }, { 15, "B7" }, { 16, "C0" }, { 0, "A0" }, { 1, "A1" }, { 2, "A2" },
};
struct range { int min, max, n; };
static struct range adc[8][64];

static void add(struct range *r, int v)
{
	if (!r->n || v < r->min) r->min = v;
	if (!r->n || v > r->max) r->max = v;
	r->n++;
}

static int pins(uint32_t out)
{
	int k = 0;
	for (int i = 0; i < 6; i++)
		k |= (out >> pin[i].bit & 1) << i;
	return k;
}

static void say(const char *a, const char *b)
{
	FILE *t = fopen("/dev/tty0", "w");
	if (t) {
		fprintf(t, "\033c\n\n\n   %s\n\n   %s\n", a, b);
		fclose(t);
	}
}

static double now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec + t.tv_nsec / 1e9;
}

static volatile uint32_t *map(int mem, off_t addr)
{
	void *p = mmap(NULL, 4096, PROT_READ, MAP_SHARED, mem, addr);
	return p == MAP_FAILED ? NULL : p;
}

static void phase(const char *label, int fd, volatile uint32_t *gpio, volatile uint32_t *sar, int secs)
{
	static const int axis[4] = { ABS_X, ABS_Y, ABS_RX, ABS_RY };
	static const char *an[4] = { "left X", "left Y", "right X", "right Y" };
	struct range ax[4] = { 0 };
	int ch = -1, key = 0;
	double end = now() + secs, next = 0, t;

	memset(adc, 0, sizeof(adc));
	while ((t = now()) < end) {
		if (t >= next) {
			struct input_absinfo a;
			for (int i = 0; i < 4; i++)
				if (!ioctl(fd, EVIOCGABS(axis[i]), &a))
					add(&ax[i], a.value);
			next = t + 0.005;
		}
		for (int i = 0; i < 200; i++) {
			uint32_t c = sar[2];		/* CTRL: 0 = idle, else channel in bits 0-2 */
			if (c) {
				ch = c & 7;
				key = pins(gpio[0]);
			} else if (ch >= 0) {		/* shortcut: DATA reads 0 once idle, so values are lost; pins and channel are right */
				add(&adc[ch][key], sar[0] & 0x3ff);
				ch = -1;
			}
		}
	}
	printf("== %s\n", label);
	for (int i = 0; i < 4; i++)
		printf("reported %-7s min %5d max %5d (%d reads)\n", an[i], ax[i].min, ax[i].max, ax[i].n);
	for (int c = 0; c < 8; c++)
		for (int k = 0; k < 64; k++)
			if (adc[c][k].n) {
				printf("adc ch%d ", c);
				for (int i = 0; i < 6; i++)
					printf(" %s=%d", pin[i].name, k >> i & 1);
				printf("  min %4d max %4d n %d\n", adc[c][k].min, adc[c][k].max, adc[c][k].n);
			}
	fflush(stdout);
}

int main(void)
{
	char path[32], name[64];
	int fd = -1;

	for (int i = 0; i < 16; i++) {
		snprintf(path, sizeof(path), "/dev/input/event%d", i);
		fd = open(path, O_RDONLY);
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

	int mem = open("/dev/mem", O_RDONLY | O_SYNC);
	if (mem < 0) {
		printf("/dev/mem: %s\n", strerror(errno));
		return 1;
	}
	volatile uint32_t *gpio = map(mem, 0xff260000), *sar = map(mem, 0xff288000);
	if (!gpio || !sar) {
		printf("mmap: %s\n", strerror(errno));
		return 1;
	}
	printf("GPIO2 out=%08x dir=%08x\n", gpio[0], gpio[1]);
	fflush(stdout);

	say("STICK TEST", "Do not touch the sticks");
	sleep(2);
	phase("REST", fd, gpio, sar, 3);
	say("Move ONLY the LEFT stick NOW", "big circles, 10 seconds");
	phase("LEFT", fd, gpio, sar, 10);
	say("STOP. Let go of the left stick", "");
	sleep(2);
	say("Move ONLY the RIGHT stick NOW", "big circles, 10 seconds");
	phase("RIGHT", fd, gpio, sar, 10);
	say("Done - thank you!", "Returning to the menu");
	printf("done\n");
	return 0;
}
