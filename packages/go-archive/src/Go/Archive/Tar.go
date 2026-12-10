package ffi

import (
	"archive/tar"
	"compress/gzip"
	"errors"
	"io"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"
)

func EntriesImpl[E, R any](fileFailed func(error) R, corrupt func(error) R, listed func([]E) R, entry func(string) func(int) func(bool) E, gzipped bool, archivePath string) R {
	entries := []E{}
	err := eachEntry(archivePath, gzipped, func(header *tar.Header, _ io.Reader) (bool, error) {
		entries = append(entries, entry(header.Name)(int(header.Size))(header.Typeflag == tar.TypeDir))
		return true, nil
	})
	if err != nil {
		return failure(fileFailed, corrupt, err)
	}
	return listed(entries)
}

func ReadEntryImpl[R any](fileFailed func(error) R, corrupt func(error) R, missing func(string) R, read func([]byte) R, gzipped bool, name string, archivePath string) R {
	var contents []byte
	found := false
	err := eachEntry(archivePath, gzipped, func(header *tar.Header, source io.Reader) (bool, error) {
		if header.Name != name || !header.FileInfo().Mode().IsRegular() {
			return true, nil
		}
		found = true
		data, err := io.ReadAll(source)
		contents = data
		return false, err
	})
	switch {
	case err != nil:
		return failure(fileFailed, corrupt, err)
	case !found:
		return missing(name)
	}
	return read(contents)
}

// ExtractImpl reads the archive twice: once to check every name before it writes anything, and
// once to write through an os.Root, so that neither a name nor a link already in the directory
// leads outside it.
func ExtractImpl[R any](fileFailed func(error) R, corrupt func(error) R, unsafe func(string) R, done R, gzipped bool, archivePath string, directory string) R {
	unsafeName := ""
	err := eachEntry(archivePath, gzipped, func(header *tar.Header, _ io.Reader) (bool, error) {
		if !isLocal(header.Name) {
			unsafeName = header.Name
			return false, nil
		}
		return true, nil
	})
	switch {
	case err != nil:
		return failure(fileFailed, corrupt, err)
	case unsafeName != "":
		return unsafe(unsafeName)
	}
	if err := os.MkdirAll(directory, 0o755); err != nil {
		return fileFailed(err)
	}
	root, err := os.OpenRoot(directory)
	if err != nil {
		return fileFailed(err)
	}
	defer root.Close()
	err = eachEntry(archivePath, gzipped, func(header *tar.Header, source io.Reader) (bool, error) {
		return true, extractOne(root, header, source)
	})
	if err != nil {
		return failure(fileFailed, corrupt, err)
	}
	return done
}

func extractOne(root *os.Root, header *tar.Header, source io.Reader) error {
	name := filepath.FromSlash(strings.TrimSuffix(header.Name, "/"))
	mode := header.FileInfo().Mode()
	if mode.IsDir() {
		if name == "" || name == "." {
			return nil
		}
		return root.MkdirAll(name, 0o755)
	}
	if !mode.IsRegular() {
		return nil
	}
	if err := root.MkdirAll(filepath.Dir(name), 0o755); err != nil {
		return err
	}
	return writeFile(root, name, permissions(mode), source)
}

func CreateImpl[R any](fileFailed func(error) R, unsafe func(string) R, done R, gzipped bool, archivePath string, names []string, contents [][]byte) R {
	for _, name := range names {
		if !isLocal(name) {
			return unsafe(name)
		}
	}
	err := writeArchive(archivePath, gzipped, func(archive *tar.Writer) error {
		now := time.Now()
		for index, name := range names {
			header := &tar.Header{Typeflag: tar.TypeReg, Name: name, Mode: 0o644, Size: int64(len(contents[index])), ModTime: now}
			if err := archive.WriteHeader(header); err != nil {
				return err
			}
			if _, err := archive.Write(contents[index]); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return fileFailed(err)
	}
	return done
}

func CreateFromDirectoryImpl[R any](fileFailed func(error) R, done R, gzipped bool, archivePath string, directory string) R {
	err := writeArchive(archivePath, gzipped, func(archive *tar.Writer) error {
		return archive.AddFS(os.DirFS(directory))
	})
	if err != nil {
		return fileFailed(err)
	}
	return done
}

// eachEntry hands each entry's header and contents to visit until it says to stop.
func eachEntry(archivePath string, gzipped bool, visit func(*tar.Header, io.Reader) (bool, error)) error {
	file, err := os.Open(archivePath)
	if err != nil {
		return err
	}
	defer file.Close()
	var source io.Reader = file
	if gzipped {
		decompressed, err := gzip.NewReader(file)
		if err != nil {
			return err
		}
		source = decompressed
	}
	archive := tar.NewReader(source)
	for {
		header, err := archive.Next()
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
		more, err := visit(header, archive)
		if err != nil || !more {
			return err
		}
	}
}

// writeArchive closes the tar writer, then the gzip writer, then the file, so that each writes
// its end into the next.
func writeArchive(archivePath string, gzipped bool, fill func(*tar.Writer) error) error {
	file, err := os.Create(archivePath)
	if err != nil {
		return err
	}
	closers := []io.Closer{}
	var destination io.Writer = file
	if gzipped {
		compressor := gzip.NewWriter(file)
		closers = append(closers, compressor)
		destination = compressor
	}
	archive := tar.NewWriter(destination)
	closers = append([]io.Closer{archive}, closers...)
	if err := fill(archive); err != nil {
		file.Close()
		return err
	}
	for _, closer := range closers {
		if err := closer.Close(); err != nil {
			file.Close()
			return err
		}
	}
	return file.Close()
}

// failure tells a file that couldn't be opened, made or written from an archive that is broken.
func failure[R any](fileFailed func(error) R, corrupt func(error) R, err error) R {
	var pathError *fs.PathError
	if errors.As(err, &pathError) {
		return fileFailed(err)
	}
	return corrupt(err)
}

// isLocal says whether the name stays inside the directory it is extracted into.
func isLocal(name string) bool {
	trimmed := strings.TrimSuffix(name, "/")
	return trimmed == "" || (filepath.IsLocal(filepath.FromSlash(trimmed)) && !path.IsAbs(trimmed) && !strings.Contains(trimmed, "\\"))
}

func permissions(mode fs.FileMode) fs.FileMode {
	if mode.Perm() == 0 {
		return 0o644
	}
	return mode.Perm()
}

func writeFile(root *os.Root, name string, mode fs.FileMode, source io.Reader) error {
	destination, err := root.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, mode)
	if err != nil {
		return err
	}
	if _, err := io.Copy(destination, source); err != nil {
		destination.Close()
		return err
	}
	return destination.Close()
}
