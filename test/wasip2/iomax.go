// How much one call moves.
//
// A read is given no more than it asked for and may be given less, and a
// write may be of no more than check-write permits: how much less is the
// host's to say.  wasi-libc's write() is one check-write and one write of
// what that permits, and tinygo's os.File.Write is one write() with no loop
// around it, so a Write of more than the host takes at once is a short one
// with no error, and a Read's count is the host's too.  The counts here are
// therefore the host's own numbers, and wasmtime's are what the suite holds
// it to: 2 MiB for a file, its -S max-io-size, and 64 KiB for each of the
// three standard streams.
//
// The standard input is one the harness makes longer than that for this
// program; the counts go to stderr, as stdout is one of the streams
// measured, and what a count says was moved is checked to be what was.
package main

import (
	"fmt"
	"os"
	"syscall"
)

func sum(b []byte) uint64 {
	var h uint64 = 1469598103934665603
	for _, c := range b {
		h ^= uint64(c)
		h *= 1099511628211
	}
	return h
}

func main() {
	const d = "/d"
	p := d + "/max.bin"

	big := make([]byte, 3<<20)
	for i := range big {
		big[i] = byte(i*13 + i>>9)
	}

	f, err := os.Create(p)
	if err != nil {
		fmt.Fprintln(os.Stderr, "create:", err)
		return
	}
	n, err := f.Write(big)
	fmt.Fprintln(os.Stderr, "file write:", n, err)
	wrote := n
	n, err = f.Write(big[:5000])
	fmt.Fprintln(os.Stderr, "file write, less:", n, err)
	f.Close()
	st, err := os.Stat(p)
	if err != nil {
		fmt.Fprintln(os.Stderr, "stat:", err)
		return
	}
	fmt.Fprintln(os.Stderr, "file size:", st.Size())

	g, err := os.Open(p)
	if err != nil {
		fmt.Fprintln(os.Stderr, "open:", err)
		return
	}
	back := make([]byte, 3<<20)
	n, err = g.Read(back)
	fmt.Fprintln(os.Stderr, "file read:", n, err, n <= wrote && sum(back[:n]) == sum(big[:n]))
	n, err = g.Read(back)
	fmt.Fprintln(os.Stderr, "file read, the rest:", n, err, sum(back[:n]) == sum(big[:n]))
	n, err = g.Read(back)
	fmt.Fprintln(os.Stderr, "file read, at the end:", n, err)
	// The read at a place: descriptor.read, where Read goes through a stream.
	// File.ReadAt asks again until it has all it wants, so this is the call
	// under it, made once.
	n, err = syscall.Pread(int(g.Fd()), back, 100)
	fmt.Fprintln(os.Stderr, "file read at:", n, err, sum(back[:n]) == sum(big[100:100+n]))
	n, err = syscall.Pread(int(g.Fd()), back, 2<<20)
	fmt.Fprintln(os.Stderr, "file read at, the rest:", n, err)
	g.Close()
	os.Remove(p)

	line := []byte("0123456789 abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ\n")
	text := make([]byte, 0, 70000+len(line))
	for len(text) < 70000 {
		text = append(text, line...)
	}
	n, err = os.Stdout.Write(text[:70000])
	fmt.Fprintln(os.Stderr, "stdout write:", n, err)
	n, err = os.Stdout.Write([]byte("\nless\n"))
	fmt.Fprintln(os.Stderr, "stdout write, less:", n, err)

	in := make([]byte, 200000)
	n, err = os.Stdin.Read(in)
	fmt.Fprintln(os.Stderr, "stdin read:", n, err, sum(in[:n]))
	n, err = os.Stdin.Read(in[:100])
	fmt.Fprintln(os.Stderr, "stdin read, less:", n, err, sum(in[:n]))
}
