/*
 * side-peek: a thin transparent layer-shell strip on the right (or left) edge.
 * Pointer enter runs the given script with "show", pointer leave with "hide".
 * Built by modules/desktop/shell.nix and run by side-peek.service.
 */
#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>

#include "wlr-layer-shell-unstable-v1-client-protocol.h"

#define EDGE_WIDTH 6
#define EDGE_HEIGHT 200

struct state {
	struct wl_display *display;
	struct wl_compositor *compositor;
	struct wl_shm *shm;
	struct wl_seat *seat;
	struct wl_pointer *pointer;
	struct zwlr_layer_shell_v1 *layer_shell;
	struct wl_surface *surface;
	struct zwlr_layer_surface_v1 *layer_surface;
	struct wl_buffer *buffer;
	void *pixels;
	size_t pixels_size;
	const char *script;
	const char *side;
	int configured;
	int quit;
};

static void run_script(struct state *s, const char *action)
{
	pid_t pid = fork();
	if (pid == 0) {
		execl(s->script, s->script, action, (char *)NULL);
		_exit(127);
	}
}

static int create_shm_file(size_t size)
{
	char name[64];
	int attempt;
	int fd;

	for (attempt = 0; attempt < 100; attempt++) {
		snprintf(name, sizeof(name), "/side-peek-%d-%d", (int)getpid(), attempt);
		fd = shm_open(name, O_RDWR | O_CREAT | O_EXCL, 0600);
		if (fd >= 0) {
			shm_unlink(name);
			if (ftruncate(fd, (off_t)size) == 0)
				return fd;
			close(fd);
			return -1;
		}
		if (errno != EEXIST)
			return -1;
	}
	return -1;
}

static void buffer_release(void *data, struct wl_buffer *buffer)
{
	(void)data;
	(void)buffer;
}

static const struct wl_buffer_listener buffer_listener = {
	.release = buffer_release,
};

static int create_buffer(struct state *s)
{
	int stride = EDGE_WIDTH * 4;
	size_t size = (size_t)stride * EDGE_HEIGHT;
	int fd = create_shm_file(size);
	void *pixels;
	struct wl_shm_pool *pool;

	if (fd < 0)
		return -1;
	pixels = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (pixels == MAP_FAILED) {
		close(fd);
		return -1;
	}
	memset(pixels, 0, size);
	pool = wl_shm_create_pool(s->shm, fd, (int32_t)size);
	if (!pool) {
		munmap(pixels, size);
		close(fd);
		return -1;
	}
	s->buffer = wl_shm_pool_create_buffer(pool, 0, EDGE_WIDTH, EDGE_HEIGHT, stride,
					      WL_SHM_FORMAT_ARGB8888);
	wl_shm_pool_destroy(pool);
	close(fd);
	if (!s->buffer) {
		munmap(pixels, size);
		return -1;
	}
	wl_buffer_add_listener(s->buffer, &buffer_listener, s);
	s->pixels = pixels;
	s->pixels_size = size;
	return 0;
}

static void pointer_enter(void *data, struct wl_pointer *pointer, uint32_t serial,
			  struct wl_surface *surface, wl_fixed_t sx, wl_fixed_t sy)
{
	struct state *s = data;

	(void)pointer;
	(void)serial;
	(void)surface;
	(void)sx;
	(void)sy;
	run_script(s, "show");
}

static void pointer_leave(void *data, struct wl_pointer *pointer, uint32_t serial,
			  struct wl_surface *surface)
{
	struct state *s = data;

	(void)pointer;
	(void)serial;
	(void)surface;
	run_script(s, "hide");
}

static void pointer_motion(void *data, struct wl_pointer *pointer, uint32_t time,
			   wl_fixed_t sx, wl_fixed_t sy)
{
	(void)data;
	(void)pointer;
	(void)time;
	(void)sx;
	(void)sy;
}

static void pointer_button(void *data, struct wl_pointer *pointer, uint32_t serial,
			   uint32_t time, uint32_t button, uint32_t state)
{
	(void)data;
	(void)pointer;
	(void)serial;
	(void)time;
	(void)button;
	(void)state;
}

static void pointer_axis(void *data, struct wl_pointer *pointer, uint32_t time,
			 uint32_t axis, wl_fixed_t value)
{
	(void)data;
	(void)pointer;
	(void)time;
	(void)axis;
	(void)value;
}

static const struct wl_pointer_listener pointer_listener = {
	.enter = pointer_enter,
	.leave = pointer_leave,
	.motion = pointer_motion,
	.button = pointer_button,
	.axis = pointer_axis,
};

static void seat_capabilities(void *data, struct wl_seat *seat, uint32_t caps)
{
	struct state *s = data;

	if ((caps & WL_SEAT_CAPABILITY_POINTER) && !s->pointer) {
		s->pointer = wl_seat_get_pointer(seat);
		wl_pointer_add_listener(s->pointer, &pointer_listener, s);
	}
}

static void seat_name(void *data, struct wl_seat *seat, const char *name)
{
	(void)data;
	(void)seat;
	(void)name;
}

static const struct wl_seat_listener seat_listener = {
	.capabilities = seat_capabilities,
	.name = seat_name,
};

static void shm_format(void *data, struct wl_shm *shm, uint32_t format)
{
	(void)data;
	(void)shm;
	(void)format;
}

static const struct wl_shm_listener shm_listener = {
	.format = shm_format,
};

static void registry_global(void *data, struct wl_registry *registry, uint32_t name,
			    const char *interface, uint32_t version)
{
	struct state *s = data;

	if (strcmp(interface, wl_compositor_interface.name) == 0) {
		s->compositor = wl_registry_bind(registry, name, &wl_compositor_interface, 1);
	} else if (strcmp(interface, wl_shm_interface.name) == 0) {
		s->shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
		wl_shm_add_listener(s->shm, &shm_listener, s);
	} else if (strcmp(interface, wl_seat_interface.name) == 0) {
		s->seat = wl_registry_bind(registry, name, &wl_seat_interface, 1);
		wl_seat_add_listener(s->seat, &seat_listener, s);
	} else if (strcmp(interface, zwlr_layer_shell_v1_interface.name) == 0) {
		uint32_t bind_version = version < 4 ? version : 4;
		s->layer_shell = wl_registry_bind(registry, name,
						  &zwlr_layer_shell_v1_interface, bind_version);
	}
}

static void registry_global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
	(void)data;
	(void)registry;
	(void)name;
}

static const struct wl_registry_listener registry_listener = {
	.global = registry_global,
	.global_remove = registry_global_remove,
};

static void surface_enter(void *data, struct wl_surface *surface, struct wl_output *output)
{
	(void)data;
	(void)surface;
	(void)output;
}

static void surface_leave(void *data, struct wl_surface *surface, struct wl_output *output)
{
	(void)data;
	(void)surface;
	(void)output;
}

static void surface_preferred_buffer_scale(void *data, struct wl_surface *surface,
					   int32_t factor)
{
	(void)data;
	(void)surface;
	(void)factor;
}

static void surface_preferred_buffer_transform(void *data, struct wl_surface *surface,
					       uint32_t transform)
{
	(void)data;
	(void)surface;
	(void)transform;
}

static const struct wl_surface_listener surface_listener = {
	.enter = surface_enter,
	.leave = surface_leave,
	.preferred_buffer_scale = surface_preferred_buffer_scale,
	.preferred_buffer_transform = surface_preferred_buffer_transform,
};

static void layer_surface_configure(void *data, struct zwlr_layer_surface_v1 *layer_surface,
				    uint32_t serial, uint32_t width, uint32_t height)
{
	struct state *s = data;

	(void)width;
	(void)height;
	zwlr_layer_surface_v1_ack_configure(layer_surface, serial);
	if (s->configured)
		return;
	if (create_buffer(s) < 0) {
		fprintf(stderr, "side-peek: could not create shm buffer\n");
		s->quit = 1;
		return;
	}
	wl_surface_attach(s->surface, s->buffer, 0, 0);
	wl_surface_damage(s->surface, 0, 0, EDGE_WIDTH, EDGE_HEIGHT);
	wl_surface_commit(s->surface);
	s->configured = 1;
}

static void layer_surface_closed(void *data, struct zwlr_layer_surface_v1 *layer_surface)
{
	struct state *s = data;

	(void)layer_surface;
	s->quit = 1;
}

static const struct zwlr_layer_surface_v1_listener layer_surface_listener = {
	.configure = layer_surface_configure,
	.closed = layer_surface_closed,
};

int main(int argc, char **argv)
{
	struct state s = {0};
	struct sigaction sa = {0};
	struct wl_registry *registry;

	if (argc != 3 || (strcmp(argv[2], "right") != 0 && strcmp(argv[2], "left") != 0)) {
		fprintf(stderr, "usage: %s <script> right|left\n", argv[0]);
		return 2;
	}
	s.script = argv[1];
	s.side = argv[2];

	/* The hover scripts are short-lived; do not leave zombies behind. */
	sa.sa_handler = SIG_IGN;
	sigaction(SIGCHLD, &sa, NULL);

	s.display = wl_display_connect(NULL);
	if (!s.display) {
		fprintf(stderr, "side-peek: cannot connect to the Wayland display\n");
		return 1;
	}
	registry = wl_display_get_registry(s.display);
	if (!registry) {
		fprintf(stderr, "side-peek: could not get the Wayland registry\n");
		wl_display_disconnect(s.display);
		return 1;
	}
	wl_registry_add_listener(registry, &registry_listener, &s);
	if (wl_display_roundtrip(s.display) < 0) {
		fprintf(stderr, "side-peek: Wayland roundtrip failed\n");
		wl_display_disconnect(s.display);
		return 1;
	}
	if (!s.compositor || !s.shm || !s.layer_shell) {
		fprintf(stderr, "side-peek: compositor, wl_shm or wlr-layer-shell is missing\n");
		wl_display_disconnect(s.display);
		return 1;
	}
	/* Let the seat's capabilities event arrive before using the pointer. */
	if (wl_display_roundtrip(s.display) < 0) {
		fprintf(stderr, "side-peek: Wayland roundtrip failed\n");
		wl_display_disconnect(s.display);
		return 1;
	}

	s.surface = wl_compositor_create_surface(s.compositor);
	if (!s.surface) {
		fprintf(stderr, "side-peek: could not create a wl_surface\n");
		wl_display_disconnect(s.display);
		return 1;
	}
	wl_surface_add_listener(s.surface, &surface_listener, &s);
	s.layer_surface = zwlr_layer_shell_v1_get_layer_surface(
		s.layer_shell, s.surface, NULL, ZWLR_LAYER_SHELL_V1_LAYER_TOP, "side-peek");
	if (!s.layer_surface) {
		fprintf(stderr, "side-peek: could not create a layer surface\n");
		wl_display_disconnect(s.display);
		return 1;
	}
	zwlr_layer_surface_v1_add_listener(s.layer_surface, &layer_surface_listener, &s);
	zwlr_layer_surface_v1_set_size(s.layer_surface, EDGE_WIDTH, EDGE_HEIGHT);
	zwlr_layer_surface_v1_set_anchor(s.layer_surface,
					 strcmp(s.side, "left") == 0
						 ? ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT
						 : ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
	zwlr_layer_surface_v1_set_exclusive_zone(s.layer_surface, 0);
	zwlr_layer_surface_v1_set_keyboard_interactivity(
		s.layer_surface, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
	wl_surface_commit(s.surface);

	while (!s.quit && wl_display_dispatch(s.display) != -1)
		;

	if (s.buffer)
		wl_buffer_destroy(s.buffer);
	if (s.layer_surface)
		zwlr_layer_surface_v1_destroy(s.layer_surface);
	if (s.surface)
		wl_surface_destroy(s.surface);
	if (s.pointer)
		wl_pointer_destroy(s.pointer);
	if (s.seat)
		wl_seat_destroy(s.seat);
	if (s.layer_shell)
		zwlr_layer_shell_v1_destroy(s.layer_shell);
	if (s.shm)
		wl_shm_destroy(s.shm);
	if (s.compositor)
		wl_compositor_destroy(s.compositor);
	if (registry)
		wl_registry_destroy(registry);
	if (s.pixels && s.pixels_size)
		munmap(s.pixels, s.pixels_size);
	wl_display_disconnect(s.display);
	return 0;
}
