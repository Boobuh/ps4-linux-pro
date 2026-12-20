/*
 * ps4-start-easter-egg — PS logo overlay on the Start button while the JWM root menu is open.
 *
 * C rewrite of ps4-start-easter-egg.py (2026-12-20). The Python version polled the X root every
 * 25 ms (query_tree + get_attributes + get_geometry per child) and burned ~40% of a core all day
 * at ~8.6 MB RSS. This one:
 *   - closed menu : blocks in XNextEvent (0% CPU, no timers)
 *   - menu open   : 30 ms tick, one XGetWindowAttributes + raise + 9 KB paint
 *   - no PIL / Python / Gtk: icon is a pre-composited raw BGRX file (48*48*4 bytes)
 *
 * Build: gcc -Os -s -o ps4-start-easter-egg-c ps4-start-easter-egg.c -lX11 -lXext
 * Icon : $PS4_START_EASTER_ICON or /usr/local/share/ps4/ps4-start-easter.bgrx
 *        (written by install-start-easter-fast-ps4.sh from psxita-tray-start-active.png)
 */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/shape.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/file.h>
#include <sys/select.h>
#include <sys/stat.h>

#define CELL 48
#define HIDE_MISS 2
#define TICK_US 30000

static Display *dpy;
static Window root, win, menu;
static GC gc;
static XImage *img;
static unsigned char pix[CELL * CELL * 4];
static int mapped, miss, win_dead;

static int xerr(Display *d, XErrorEvent *e)
{
	(void)d;
	(void)e;
	return 0; /* menus are short-lived: BadWindow races are expected */
}

/* Start menu = override-redirect window under the Start button (observed ~150x360+0+47). */
static int is_root_menu(Window w)
{
	Window r;
	int x, y;
	unsigned int ww, hh, bw, dp;
	if (!XGetGeometry(dpy, w, &r, &x, &y, &ww, &hh, &bw, &dp))
		return 0;
	return y >= 8 && y <= 70 && x <= 48 && hh >= 100 && hh <= 900 && ww >= 90 && ww <= 520;
}

/* Other tooling (ps4-tray-order-lock clear_dock_plugs) may destroy small top-left windows,
 * so the overlay is created on demand and re-created whenever it is found dead. */
static void create_overlay(void)
{
	XSetWindowAttributes at;
	XClassHint ch = { "ps4-start-easter", "ps4-start-easter" };
	int ev, er;
	int scr = DefaultScreen(dpy);

	at.override_redirect = True;
	at.background_pixel = BlackPixel(dpy, scr);
	at.event_mask = ExposureMask;
	win = XCreateWindow(dpy, root, 0, 0, CELL, CELL, 0, CopyFromParent, InputOutput, CopyFromParent,
			    CWOverrideRedirect | CWBackPixel | CWEventMask, &at);
	XStoreName(dpy, win, "ps4-start-easter");
	XSetClassHint(dpy, win, &ch);
	if (XShapeQueryExtension(dpy, &ev, &er)) /* click-through so Start still gets presses */
		XShapeCombineRectangles(dpy, win, ShapeInput, 0, 0, NULL, 0, ShapeSet, Unsorted);
	win_dead = 0;
	mapped = 0;
}

static void paint(void)
{
	XPutImage(dpy, win, gc, img, 0, 0, 0, 0, CELL, CELL);
}

static void show(void)
{
	if (win_dead)
		create_overlay();
	XMapRaised(dpy, win); /* raise every tick: JWM hover redraw can restack the tray above us */
	paint();
	XFlush(dpy);
	mapped = 1;
	miss = 0;
}

static void hide(void)
{
	if (mapped && !win_dead)
		XUnmapWindow(dpy, win);
	XFlush(dpy);
	mapped = 0;
	menu = 0;
	miss = 0;
}

static int menu_still_open(void)
{
	XWindowAttributes a;
	if (!menu)
		return 0;
	if (!XGetWindowAttributes(dpy, menu, &a))
		return 0;
	return a.map_state == IsViewable;
}

static void tick(void)
{
	if (!menu)
		return;
	if (menu_still_open()) {
		show();
	} else if (++miss >= HIDE_MISS) {
		hide();
	}
}

static void handle(XEvent *ev)
{
	switch (ev->type) {
	case MapNotify:
		if (ev->xmap.window != win && is_root_menu(ev->xmap.window)) {
			menu = ev->xmap.window;
			show();
		}
		break;
	case DestroyNotify:
		if (ev->xdestroywindow.window == win) {
			win_dead = 1;
			mapped = 0;
		} else if (ev->xdestroywindow.window == menu) {
			hide();
		}
		break;
	case UnmapNotify:
		if (ev->xunmap.window == menu)
			tick(); /* confirm on next ticks; avoids flicker on transient unmaps */
		break;
	case Expose:
		if (ev->xexpose.window == win && mapped)
			paint();
		break;
	}
}

static int load_icon(void)
{
	const char *p = getenv("PS4_START_EASTER_ICON");
	FILE *f;
	size_t n;
	if (!p || !*p)
		p = "/usr/local/share/ps4/ps4-start-easter.bgrx";
	f = fopen(p, "rb");
	if (!f)
		return -1;
	n = fread(pix, 1, sizeof pix, f);
	fclose(f);
	return n == sizeof pix ? 0 : -1;
}

static int single_instance(void)
{
	char path[96];
	int fd;
	snprintf(path, sizeof path, "/run/user/%u/ps4-start-easter.lock", (unsigned)getuid());
	fd = open(path, O_CREAT | O_RDWR, 0644);
	if (fd < 0)
		return 1; /* no runtime dir: run anyway */
	if (flock(fd, LOCK_EX | LOCK_NB) != 0)
		return 0;
	dprintf(fd, "%d\n", (int)getpid());
	return 1; /* fd stays open for the process lifetime */
}

int main(void)
{
	struct stat st;
	const char *xa;
	int fd, scr;

	/* empty ~/.Xauthority after reboot breaks local :0 — same guard as the Python version */
	xa = getenv("XAUTHORITY");
	if (xa && (stat(xa, &st) != 0 || st.st_size == 0))
		unsetenv("XAUTHORITY");
	if (!getenv("DISPLAY"))
		setenv("DISPLAY", ":0", 1);

	if (!single_instance())
		return 0;
	if (load_icon() != 0) {
		fprintf(stderr, "ps4-start-easter: icon missing/short\n");
		return 1;
	}
	if (!(dpy = XOpenDisplay(NULL))) {
		fprintf(stderr, "ps4-start-easter: no display\n");
		return 1;
	}
	XSetErrorHandler(xerr);
	scr = DefaultScreen(dpy);
	root = RootWindow(dpy, scr);

	gc = XCreateGC(dpy, root, 0, NULL);
	img = XCreateImage(dpy, DefaultVisual(dpy, scr), DefaultDepth(dpy, scr), ZPixmap, 0, (char *)pix,
			   CELL, CELL, 32, 0);
	if (!img)
		return 1;
	create_overlay();
	XSelectInput(dpy, root, SubstructureNotifyMask);
	XFlush(dpy);

	fd = ConnectionNumber(dpy);
	for (;;) {
		XEvent ev;
		if (!menu) { /* idle: block forever, zero wakeups */
			XNextEvent(dpy, &ev);
			handle(&ev);
		} else {
			fd_set rf;
			struct timeval tv = { 0, TICK_US };
			FD_ZERO(&rf);
			FD_SET(fd, &rf);
			if (!XPending(dpy))
				select(fd + 1, &rf, NULL, NULL, &tv);
			while (XPending(dpy)) {
				XNextEvent(dpy, &ev);
				handle(&ev);
			}
			tick();
		}
	}
}
