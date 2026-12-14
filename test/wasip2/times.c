/* What wasi-libc makes of futimens, utimensat, posix_fadvise and
   clock_getres on wasip2: descriptor.set-times, set-times-at and advise,
   and the two clocks' resolution -- calls no Go or Rust program of the
   suites makes, which a C program makes by its library.

   Times are set to values of the program's own and read back by stat, so
   nothing printed depends on when it runs; a time set to "now" is shown
   only as being near the clock's. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static void show(const char *what, int r) {
  if (r < 0) printf("%s: %s\n", what, strerror(errno));
  else printf("%s: ok\n", what);
}

static void times_of(const char *what, const struct stat *st) {
  printf("  %s: atime %lld.%09ld mtime %lld.%09ld\n", what,
         (long long)st->st_atim.tv_sec, st->st_atim.tv_nsec,
         (long long)st->st_mtim.tv_sec, st->st_mtim.tv_nsec);
}

static void stat_times(const char *path) {
  struct stat st;
  if (stat(path, &st) < 0) { printf("  stat %s: %s\n", path, strerror(errno)); return; }
  times_of(path, &st);
}

static void lstat_times(const char *path) {
  struct stat st;
  if (lstat(path, &st) < 0) { printf("  lstat %s: %s\n", path, strerror(errno)); return; }
  times_of(path, &st);
}

static int near_now(const struct timespec *t) {
  struct timespec now;
  clock_gettime(CLOCK_REALTIME, &now);
  long long d = (long long)now.tv_sec - (long long)t->tv_sec;
  return d >= -60 && d <= 60;
}

int main(void) {
  struct timespec ts;
  show("clock_getres realtime", clock_getres(CLOCK_REALTIME, &ts));
  printf("  %lld.%09ld\n", (long long)ts.tv_sec, ts.tv_nsec);
  show("clock_getres monotonic", clock_getres(CLOCK_MONOTONIC, &ts));
  printf("  a nanosecond to a millisecond: %d\n",
         ts.tv_sec == 0 && ts.tv_nsec >= 1 && ts.tv_nsec <= 1000000);

  /* a descriptor's times: both, one and not the other, and now */
  int fd = open("/d/seed.txt", O_RDWR);
  show("open seed.txt", fd);
  struct timespec both[2] = { { 1000000000, 123456789 }, { 1500000000, 987654321 } };
  show("futimens both", futimens(fd, both));
  stat_times("/d/seed.txt");
  struct timespec mtime_only[2] = { { 0, UTIME_OMIT }, { 1600000000, 5 } };
  show("futimens mtime alone", futimens(fd, mtime_only));
  stat_times("/d/seed.txt");
  struct timespec atime_only[2] = { { 1700000000, 999999999 }, { 0, UTIME_OMIT } };
  show("futimens atime alone", futimens(fd, atime_only));
  stat_times("/d/seed.txt");
  struct timespec neither[2] = { { 0, UTIME_OMIT }, { 0, UTIME_OMIT } };
  show("futimens neither", futimens(fd, neither));
  stat_times("/d/seed.txt");
  struct timespec now[2] = { { 0, UTIME_NOW }, { 0, UTIME_NOW } };
  show("futimens now", futimens(fd, now));
  struct stat st;
  show("fstat", fstat(fd, &st));
  printf("  both near the clock: %d %d\n", near_now(&st.st_atim), near_now(&st.st_mtim));
  struct timespec epoch[2] = { { 0, 0 }, { 0, 1 } };
  show("futimens the epoch", futimens(fd, epoch));
  stat_times("/d/seed.txt");

  /* a descriptor opened to read has its times set all the same */
  int rd = open("/d/sub/inner.txt", O_RDONLY);
  show("open inner.txt to read", rd);
  show("futimens on it", futimens(rd, both));
  stat_times("/d/sub/inner.txt");
  close(rd);

  /* a directory's own */
  int dd = open("/d/sub", O_RDONLY | O_DIRECTORY);
  show("open sub", dd);
  show("futimens a directory", futimens(dd, both));
  stat_times("/d/sub");

  /* by a name: through a link, and the link's own */
  struct timespec named[2] = { { 1100000000, 1 }, { 1200000000, 2 } };
  show("utimensat a file", utimensat(AT_FDCWD, "/d/sub/inner.txt", named, 0));
  stat_times("/d/sub/inner.txt");
  struct timespec through[2] = { { 1300000000, 3 }, { 1400000000, 4 } };
  show("utimensat through a link", utimensat(AT_FDCWD, "/d/inside", through, 0));
  stat_times("/d/seed.txt");
  struct timespec link_own[2] = { { 900000000, 7 }, { 800000000, 8 } };
  show("utimensat a link's own",
       utimensat(AT_FDCWD, "/d/inside", link_own, AT_SYMLINK_NOFOLLOW));
  lstat_times("/d/inside");
  stat_times("/d/seed.txt");
  show("utimensat under a directory", utimensat(dd, "inner.txt", through, 0));
  stat_times("/d/sub/inner.txt");
  show("utimensat a directory", utimensat(AT_FDCWD, "/d/sub", named, 0));
  stat_times("/d/sub");
  show("utimensat a link to a directory", utimensat(AT_FDCWD, "/d/subdir-link", through, 0));
  stat_times("/d/sub");

  /* what there is no such file for, and what the sandbox does not reach */
  show("utimensat nothing", utimensat(AT_FDCWD, "/d/absent", named, 0));
  show("utimensat under nothing", utimensat(AT_FDCWD, "/d/absent/x", named, 0));
  show("utimensat under a file", utimensat(AT_FDCWD, "/d/seed.txt/x", named, 0));
  show("utimensat a dangling link", utimensat(AT_FDCWD, "/d/dangling", named, 0));
  show("utimensat a dangling link's own",
       utimensat(AT_FDCWD, "/d/dangling", link_own, AT_SYMLINK_NOFOLLOW));
  lstat_times("/d/dangling");
  show("utimensat an absolute link", utimensat(AT_FDCWD, "/d/abs-link", named, 0));
  show("utimensat a link that climbs", utimensat(AT_FDCWD, "/d/rel-link", named, 0));
  show("utimensat a link out", utimensat(AT_FDCWD, "/d/up", named, 0));
  show("utimensat by a link out", utimensat(AT_FDCWD, "/d/up/x", named, 0));
  show("utimensat dot dot", utimensat(AT_FDCWD, "/d/../x", named, 0));
  show("utimensat the absolute link's own",
       utimensat(AT_FDCWD, "/d/abs-link", link_own, AT_SYMLINK_NOFOLLOW));
  lstat_times("/d/abs-link");

  /* advice: every kind on a file, any on a directory */
  static const int advice[6] = { POSIX_FADV_NORMAL, POSIX_FADV_SEQUENTIAL, POSIX_FADV_RANDOM,
                                 POSIX_FADV_WILLNEED, POSIX_FADV_DONTNEED, POSIX_FADV_NOREUSE };
  static const char *const names[6] = { "normal", "sequential", "random", "will-need",
                                        "dont-need", "no-reuse" };
  for (int i = 0; i < 6; i++) {
    int e = posix_fadvise(fd, 0, 4, advice[i]);
    printf("posix_fadvise %s: %s\n", names[i], e ? strerror(e) : "ok");
  }
  int e = posix_fadvise(fd, 1, 0, POSIX_FADV_WILLNEED);
  printf("posix_fadvise to the end: %s\n", e ? strerror(e) : "ok");
  e = posix_fadvise(fd, 1 << 20, 1 << 20, POSIX_FADV_WILLNEED);
  printf("posix_fadvise past the end: %s\n", e ? strerror(e) : "ok");
  e = posix_fadvise(dd, 0, 0, POSIX_FADV_NORMAL);
  printf("posix_fadvise a directory: %s\n", e ? strerror(e) : "ok");
  e = posix_fadvise(dd, 0, 0, POSIX_FADV_WILLNEED);
  printf("posix_fadvise will-need a directory: %s\n", e ? strerror(e) : "ok");

  close(dd);
  close(fd);
  return 0;
}
