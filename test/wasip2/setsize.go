// set-size and sync, which a tinygo guest reaches through wasi-libc's
// truncate and fsync.
//
// A file is made longer and shorter and read back, so the bytes a longer one
// gains are seen to be zeros and the ones a shorter one loses to be gone; the
// length is taken from stat as well as from what a read returns, which are
// two calls of the host's.  tinygo's File.Truncate goes by the file's name,
// as os.Truncate does, and wasi-libc opens that to write and sets the size
// of what it opened: so a File that may only read is truncated all the same,
// and what is refused is a directory, a name that is not there and a length
// no file has.  sync is asked of a file that was written, of one only read
// and of a directory.
package main

import (
	"fmt"
	"os"
)

func size(p string) int64 {
	st, err := os.Stat(p)
	if err != nil {
		return -1
	}
	return st.Size()
}

func main() {
	const d = "/d"
	p := d + "/sized.bin"

	f, err := os.Create(p)
	if err != nil {
		fmt.Println("create:", err)
		return
	}
	f.Write([]byte("0123456789"))
	fmt.Println("grow:", f.Truncate(4100), size(p))
	b, _ := os.ReadFile(p)
	zeros := true
	for _, c := range b[10:] {
		zeros = zeros && c == 0
	}
	fmt.Printf("grown: %d %q %v\n", len(b), string(b[:10]), zeros)
	fmt.Println("shrink:", f.Truncate(4), size(p))
	// written past the end, at a place it names -- descriptor.write, where a
	// Write goes through a stream -- it leaves a hole behind it, of zeros
	n, err := f.WriteAt([]byte("ab"), 10)
	fmt.Println("write at:", n, err)
	b, _ = os.ReadFile(p)
	fmt.Printf("shrunk: %d %q\n", len(b), string(b))
	fmt.Println("same:", f.Truncate(12), size(p))
	fmt.Println("empty:", f.Truncate(0), size(p))
	fmt.Println("huge:", f.Truncate(1<<62) != nil, size(p))
	fmt.Println("negative:", f.Truncate(-1) != nil, size(p))
	fmt.Println("sync written:", f.Sync())
	f.Close()
	fmt.Println("closed:", f.Truncate(1) != nil, f.Sync() != nil)

	os.WriteFile(p, []byte("read only"), 0644)
	r, err := os.Open(p)
	if err != nil {
		fmt.Println("open:", err)
		return
	}
	fmt.Println("read-only:", r.Truncate(2), size(p))
	fmt.Println("sync read-only:", r.Sync())
	r.Close()

	dir, err := os.Open(d)
	if err != nil {
		fmt.Println("open dir:", err)
		return
	}
	fmt.Println("directory:", dir.Truncate(0))
	fmt.Println("sync directory:", dir.Sync())
	dir.Close()

	fmt.Println("by name:", os.Truncate(p, 3), size(p))
	fmt.Println("by name, absent:", os.Truncate(d+"/absent", 3))
	fmt.Println("by name, directory:", os.Truncate(d+"/sub", 3))
}
