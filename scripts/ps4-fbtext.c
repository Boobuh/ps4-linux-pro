/* ps4-fbtext — blit white 8x8 text onto PS4 BGRX framebuffer.
 * Built musl-static for initramfs. Usage:
 *   ps4-fbtext [--fb /dev/fb0] [--y N] [--center] [--clear-line] "message"
 *   ps4-fbtext --status-file /run/ps4-boot-status [--elapsed SEC] ...
 */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

/* Public-domain 8x8 font, ASCII 32..127 (96 glyphs). Row-major, MSB = left. */
static const unsigned char font8x8_basic[96][8] = {
#include "ps4-fbtext-font.inc"
};

static int fb_w = 1920, fb_h = 1080, fb_bpp = 32, fb_stride = 0;

static int read_sys_int(const char *path, int def) {
	char buf[64];
	int fd = open(path, O_RDONLY);
	if (fd < 0) return def;
	ssize_t n = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	if (n <= 0) return def;
	buf[n] = 0;
	return atoi(buf);
}

static void read_geom(void) {
	fb_w = 1920;
	fb_h = 1080;
	char vs[64];
	int fd = open("/sys/class/graphics/fb0/virtual_size", O_RDONLY);
	if (fd >= 0) {
		ssize_t n = read(fd, vs, sizeof(vs) - 1);
		close(fd);
		if (n > 0) {
			vs[n] = 0;
			int w = 0, h = 0;
			if (sscanf(vs, "%d,%d", &w, &h) == 2 && w > 0 && h > 0) {
				fb_w = w;
				fb_h = h;
			}
		}
	}
	fb_bpp = read_sys_int("/sys/class/graphics/fb0/bits_per_pixel", 32);
	fb_stride = read_sys_int("/sys/class/graphics/fb0/stride", fb_w * (fb_bpp / 8));
	if (fb_stride <= 0) fb_stride = fb_w * 4;
}

static void put_px(uint8_t *fb, int x, int y, uint8_t b, uint8_t g, uint8_t r) {
	if (x < 0 || y < 0 || x >= fb_w || y >= fb_h) return;
	uint8_t *p = fb + (size_t)y * (size_t)fb_stride + (size_t)x * 4u;
	p[0] = b;
	p[1] = g;
	p[2] = r;
	p[3] = 0;
}

static void draw_char(uint8_t *fb, int x, int y, unsigned char c, int scale) {
	if (c < 32 || c > 127) c = '?';
	const unsigned char *g = font8x8_basic[c - 32];
	for (int row = 0; row < 8; row++) {
		unsigned char bits = g[row];
		for (int col = 0; col < 8; col++) {
			if (bits & (0x80 >> col)) {
				for (int dy = 0; dy < scale; dy++)
					for (int dx = 0; dx < scale; dx++)
						put_px(fb, x + col * scale + dx, y + row * scale + dy, 0xff, 0xff, 0xff);
			}
		}
	}
}

static void clear_band(uint8_t *fb, int y, int band_h, uint8_t b, uint8_t g, uint8_t r) {
	/* PS3 blue default band clear so previous longer text doesn't ghost */
	if (y < 0) y = 0;
	if (y + band_h > fb_h) band_h = fb_h - y;
	for (int yy = 0; yy < band_h; yy++) {
		for (int xx = 0; xx < fb_w; xx++)
			put_px(fb, xx, y + yy, b, g, r);
	}
}

int main(int argc, char **argv) {
	const char *fbpath = "/dev/fb0";
	const char *status_file = NULL;
	const char *msg = NULL;
	int y = -1;
	int center = 1;
	int clear_line = 1;
	int scale = 2;
	int elapsed = -1;
	int under_spinner = 1;

	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--fb") && i + 1 < argc) fbpath = argv[++i];
		else if (!strcmp(argv[i], "--y") && i + 1 < argc) { y = atoi(argv[++i]); under_spinner = 0; }
		else if (!strcmp(argv[i], "--center")) center = 1;
		else if (!strcmp(argv[i], "--left")) center = 0;
		else if (!strcmp(argv[i], "--no-clear")) clear_line = 0;
		else if (!strcmp(argv[i], "--scale") && i + 1 < argc) scale = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--status-file") && i + 1 < argc) status_file = argv[++i];
		else if (!strcmp(argv[i], "--elapsed") && i + 1 < argc) elapsed = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--under-spinner")) under_spinner = 1;
		else if (argv[i][0] != '-') { msg = argv[i]; break; }
	}

	char buf[256];
	buf[0] = 0;
	if (status_file) {
		int fd = open(status_file, O_RDONLY);
		if (fd >= 0) {
			ssize_t n = read(fd, buf, sizeof(buf) - 1);
			close(fd);
			if (n > 0) {
				buf[n] = 0;
				while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) buf[--n] = 0;
			}
		}
		if (!buf[0]) snprintf(buf, sizeof(buf), "booting…");
		msg = buf;
	}
	if (!msg || !msg[0]) msg = "booting…";

	char line[300];
	if (elapsed >= 0)
		snprintf(line, sizeof(line), "%s  (%ds)", msg, elapsed);
	else
		snprintf(line, sizeof(line), "%s", msg);

	/* trim length for screen */
	size_t len = strlen(line);
	if (len > 72) {
		line[69] = '.';
		line[70] = '.';
		line[71] = '.';
		line[72] = 0;
		len = 72;
	}

	read_geom();
	if (fb_bpp != 32) {
		fprintf(stderr, "ps4-fbtext: need 32bpp fb (got %d)\n", fb_bpp);
		return 1;
	}

	int fd = open(fbpath, O_RDWR);
	if (fd < 0) {
		perror(fbpath);
		return 1;
	}
	size_t map_sz = (size_t)fb_stride * (size_t)fb_h;
	uint8_t *fb = mmap(NULL, map_sz, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (fb == MAP_FAILED) {
		perror("mmap");
		close(fd);
		return 1;
	}

	int glyph_w = 8 * scale;
	int glyph_h = 8 * scale;
	int text_w = (int)len * glyph_w;
	int x = center ? (fb_w - text_w) / 2 : 24;
	if (x < 0) x = 0;

	/* Center in band between spinner bottom and screen bottom
	 * (compose() spin_bot ≈ 847 @ 1080p — see generate-boot-splash.py). */
	if (y < 0) {
		if (under_spinner) {
			int spin_bot = (fb_h * 847) / 1080;
			int band = fb_h - spin_bot;
			y = spin_bot + (band - glyph_h) / 2;
			if (y < spin_bot) y = spin_bot;
		} else
			y = fb_h - glyph_h - 24;
	}
	if (y + glyph_h + 4 > fb_h) y = fb_h - glyph_h - 4;

	if (clear_line) {
		/* PS3 blue #0070D1 → BGR */
		clear_band(fb, y - 4, glyph_h + 12, 0xd1, 0x70, 0x00);
	}

	for (size_t i = 0; i < len; i++)
		draw_char(fb, x + (int)i * glyph_w, y, (unsigned char)line[i], scale);

	munmap(fb, map_sz);
	close(fd);
	return 0;
}
