package ffi

import (
	"archive/zip"
	"errors"
	"io"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"
)

func EntriesImpl[E, R any](fileFailed func(error) R, corrupt func(error) R, listed func([]E) R, entry func(string) func(int) func(bool) E, archivePath string) R {
	archive, err := zip.OpenReader(archivePath)
	if err != nil {
		return failure(fileFailed, corrupt, err)
	}
	defer archive.Close()
	entries := make([]E, 0, len(archive.File))
	for _, file := range archive.File {
		entries = append(entries, entry(file.Name)(int(file.UncompressedSize64))(file.FileInfo().IsDir()))
	}
	return listed(entries)
}

func ReadEntryImpl[R any](fileFailed func(error) R, corrupt func(error) R, missing func(string) R, read func([]byte) R, name string, archivePath string) R {
	archive, err := zip.OpenReader(archivePath)
	if err != nil {
		return failure(fileFailed, corrupt, err)
	}
	defer archive.Close()
	for _, file := range archive.File {
		if file.Name != name || file.FileInfo().IsDir() {
			continue
		}
		contents, err := readAll(file)
		if err != nil {
			return corrupt(err)
		}
		return read(contents)
	}
	return missing(name)
}

// ExtractImpl checks every name before it writes anything, and writes through an os.Root, so that
// neither a name nor a link already in the directory leads outside it.
func ExtractImpl[R any](fileFailed func(error) R, corrupt func(error) R, unsafe func(string) R, done R, archivePath string, directory string) R {
	archive, err := zip.OpenReader(archivePath)
	if err != nil {
		return failure(fileFailed, corrupt, err)
	}
	defer archive.Close()
	for _, file := range archive.File {
		if !isLocal(file.Name) {
			return unsafe(file.Name)
		}
	}
	if err := os.MkdirAll(directory, 0o755); err != nil {
		return fileFailed(err)
	}
	root, err := os.OpenRoot(directory)
	if err != nil {
		return fileFailed(err)
	}
	defer root.Close()
	for _, file := range archive.File {
		if err := extractOne(root, file); err != nil {
			return failure(fileFailed, corrupt, err)
		}
	}
	return done
}

func extractOne(root *os.Root, file *zip.File) error {
	name := filepath.FromSlash(strings.TrimSuffix(file.Name, "/"))
	mode := file.Mode()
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
	source, err := file.Open()
	if err != nil {
		return err
	}
	defer source.Close()
	return writeFile(root, name, permissions(mode), source)
}

func CreateImpl[R any](fileFailed func(error) R, unsafe func(string) R, done R, archivePath string, names []string, contents [][]byte) R {
	for _, name := range names {
		if !isLocal(name) {
			return unsafe(name)
		}
	}
	file, err := os.Create(archivePath)
	if err != nil {
		return fileFailed(err)
	}
	archive := zip.NewWriter(file)
	now := time.Now()
	for index, name := range names {
		header := &zip.FileHeader{Name: name, Method: zip.Deflate, Modified: now}
		header.SetMode(0o644)
		entry, err := archive.CreateHeader(header)
		if err == nil {
			_, err = entry.Write(contents[index])
		}
		if err != nil {
			file.Close()
			return fileFailed(err)
		}
	}
	if err := closeBoth(archive, file); err != nil {
		return fileFailed(err)
	}
	return done
}

func CreateFromDirectoryImpl[R any](fileFailed func(error) R, done R, archivePath string, directory string) R {
	file, err := os.Create(archivePath)
	if err != nil {
		return fileFailed(err)
	}
	archive := zip.NewWriter(file)
	if err := archive.AddFS(os.DirFS(directory)); err != nil {
		file.Close()
		return fileFailed(err)
	}
	if err := closeBoth(archive, file); err != nil {
		return fileFailed(err)
	}
	return done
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

func readAll(file *zip.File) ([]byte, error) {
	source, err := file.Open()
	if err != nil {
		return nil, err
	}
	defer source.Close()
	return io.ReadAll(source)
}

func closeBoth(archive io.Closer, file *os.File) error {
	if err := archive.Close(); err != nil {
		file.Close()
		return err
	}
	return file.Close()
}
