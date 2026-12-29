package main

import (
	"bufio"
	"crypto/aes"
	"crypto/cipher"
	"crypto/pbkdf2"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"strings"

	lzfse "github.com/blacktop/lzfse-cgo"
)

// The .vault format is documented in ../../docs/vault-format.md. The constants
// and binary layout below mirror exactly what the iOS/macOS app writes in
// VaultExportService.swift. Anything that diverges from that file is a bug.

const (
	vaultMagic   = "SVEX"
	vaultVersion = 2

	archiveMagic   = "SVAR"
	archiveVersion = 1

	domainMedia              = 1
	domainLivePhotoCompanion = 2
	domainAlbumCover         = 3

	codecRaw   = 0
	codecLZFSE = 1

	maxHeaderBytes     = 2 << 20
	maxCiphertextBytes = 32 << 20
	maxManifestBytes   = 64 << 20
	maxPathBytes       = 4096
	maxPlaintextChunk  = 16 << 20
	minKDFRounds       = 10_000
	maxKDFRounds       = 5_000_000
	minSaltBytes       = 16
	maxSaltBytes       = 64
)

// ErrWrongPassword is returned when AES-GCM authentication fails, which almost
// always means the supplied password is wrong (or the file is corrupted).
var ErrWrongPassword = errors.New("incorrect password or corrupted backup file")

// vaultHeader is the cleartext JSON header at the front of every .vault file.
type vaultHeader struct {
	ExportedAt       string `json:"exportedAt"`
	AppName          string `json:"appName"`
	FormatVersion    int    `json:"formatVersion"`
	PartIndex        int    `json:"partIndex"`
	TotalParts       int    `json:"totalParts"`
	ArchiveEncoding  string `json:"archiveEncoding"`
	Cipher           string `json:"cipher"`
	ChunkSize        int    `json:"chunkSize"`
	ArchiveByteCount int64  `json:"archiveByteCount"`
	KDF              struct {
		Algorithm  string `json:"algorithm"`
		Rounds     int    `json:"rounds"`
		SaltBase64 string `json:"saltBase64"`
	} `json:"kdf"`
}

// manifest is the JSON index stored (encrypted) inside the SVAR archive.
type manifest struct {
	ExportedAt    string          `json:"exportedAt"`
	SpaceRawValue string          `json:"spaceRawValue"`
	PartIndex     int             `json:"partIndex"`
	TotalParts    int             `json:"totalParts"`
	Albums        []manifestAlbum `json:"albums"`
	Items         []manifestItem  `json:"items"`
	BlobEntries   []blobEntry     `json:"blobEntries"`
}

type manifestItem struct {
	Name              string `json:"name"`
	RelativePath      string `json:"relativePath"`
	OriginalFilename  string `json:"originalFilename"`
	MediaKindRawValue string `json:"mediaKindRawValue"`
	IsInTrash         bool   `json:"isInTrash"`
	// Set for Live Photos; points at a domainLivePhotoCompanion blob.
	LivePhotoCompanionRelativePath string `json:"livePhotoCompanionRelativePath"`
}

type manifestAlbum struct {
	Name                   string `json:"name"`
	CoverImageRelativePath string `json:"coverImageRelativePath"`
}

type blobEntry struct {
	RelativePath string `json:"relativePath"`
	SourceDomain uint8  `json:"sourceDomain"`
	ByteCount    int64  `json:"byteCount"`
}

// reader is a small big-endian binary reader over a buffered stream.
type reader struct {
	r *bufio.Reader
}

func newReader(r io.Reader) *reader {
	return &reader{r: bufio.NewReaderSize(r, 1<<20)}
}

func (rd *reader) full(n int) ([]byte, error) {
	if n < 0 {
		return nil, fmt.Errorf("negative length %d", n)
	}
	buf := make([]byte, n)
	if _, err := io.ReadFull(rd.r, buf); err != nil {
		return nil, err
	}
	return buf, nil
}

func (rd *reader) u8() (uint8, error) {
	b, err := rd.full(1)
	if err != nil {
		return 0, err
	}
	return b[0], nil
}

func (rd *reader) u32() (uint32, error) {
	b, err := rd.full(4)
	if err != nil {
		return 0, err
	}
	return binary.BigEndian.Uint32(b), nil
}

func (rd *reader) u64() (uint64, error) {
	b, err := rd.full(8)
	if err != nil {
		return 0, err
	}
	return binary.BigEndian.Uint64(b), nil
}

// svexDecryptReader streams AES-GCM-decrypted SVAR plaintext directly from an
// open .vault file without writing a multi-GB plaintext archive to /tmp.
type svexDecryptReader struct {
	rd            *reader
	header        vaultHeader
	gcm           cipher.AEAD
	expectedChunk uint32
	delivered     int64
	sealedBuf     []byte
	cur           []byte
	eof           bool
}

func openVaultStream(r io.Reader, password string) (*svexDecryptReader, error) {
	rd := newReader(r)

	magic, err := rd.full(len(vaultMagic))
	if err != nil {
		return nil, fmt.Errorf("read magic: %w", err)
	}
	if string(magic) != vaultMagic {
		return nil, fmt.Errorf("not a .vault file (bad magic %q)", magic)
	}
	version, err := rd.u8()
	if err != nil {
		return nil, err
	}
	if version != vaultVersion {
		return nil, fmt.Errorf("unsupported .vault version %d (this tool handles version %d)", version, vaultVersion)
	}

	headerLen, err := rd.u32()
	if err != nil {
		return nil, err
	}
	if headerLen == 0 || headerLen > maxHeaderBytes {
		return nil, fmt.Errorf("invalid header length %d", headerLen)
	}
	headerBytes, err := rd.full(int(headerLen))
	if err != nil {
		return nil, fmt.Errorf("read header: %w", err)
	}
	var header vaultHeader
	if err := json.Unmarshal(headerBytes, &header); err != nil {
		return nil, fmt.Errorf("decode header JSON: %w", err)
	}

	// Format 3 only adds blob domains (Live Photo videos, album covers).
	if (header.FormatVersion != 2 && header.FormatVersion != 3) ||
		header.ArchiveEncoding != "chunked-lzfse-v1" ||
		header.Cipher != "aes-gcm-chunked-archive" {
		return nil, fmt.Errorf("unsupported backup format (version=%d encoding=%q cipher=%q)",
			header.FormatVersion, header.ArchiveEncoding, header.Cipher)
	}
	if header.ArchiveByteCount < 0 {
		return nil, fmt.Errorf("invalid archiveByteCount %d", header.ArchiveByteCount)
	}
	if header.KDF.Algorithm != "pbkdf2-sha256" {
		return nil, fmt.Errorf("unsupported key derivation %q", header.KDF.Algorithm)
	}
	if header.KDF.Rounds < minKDFRounds || header.KDF.Rounds > maxKDFRounds {
		return nil, fmt.Errorf("unsupported KDF rounds %d", header.KDF.Rounds)
	}

	salt, err := base64.StdEncoding.DecodeString(header.KDF.SaltBase64)
	if err != nil {
		return nil, fmt.Errorf("decode salt: %w", err)
	}
	if len(salt) < minSaltBytes || len(salt) > maxSaltBytes {
		return nil, fmt.Errorf("invalid KDF salt length %d", len(salt))
	}
	key, err := pbkdf2.Key(sha256.New, password, salt, header.KDF.Rounds, 32)
	if err != nil {
		return nil, fmt.Errorf("derive key: %w", err)
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}

	return &svexDecryptReader{
		rd:     rd,
		header: header,
		gcm:    gcm,
	}, nil
}

func (s *svexDecryptReader) Read(p []byte) (int, error) {
	for len(s.cur) == 0 {
		if s.eof {
			return 0, io.EOF
		}
		if err := s.nextChunk(); err != nil {
			return 0, err
		}
	}
	n := copy(p, s.cur)
	s.cur = s.cur[n:]
	return n, nil
}

func (s *svexDecryptReader) nextChunk() error {
	chunkIndex, err := s.rd.u32()
	if err == io.EOF {
		s.eof = true
		if s.delivered != s.header.ArchiveByteCount {
			return fmt.Errorf("archive truncated: read %d bytes, header expected %d", s.delivered, s.header.ArchiveByteCount)
		}
		return io.EOF
	}
	if err != nil {
		return err
	}
	if chunkIndex != s.expectedChunk {
		return fmt.Errorf("chunk out of order: got %d want %d", chunkIndex, s.expectedChunk)
	}
	plaintextLen, err := s.rd.u64()
	if err != nil {
		return err
	}
	if plaintextLen > maxCiphertextBytes {
		return fmt.Errorf("chunk %d: plaintext length %d exceeds limit", chunkIndex, plaintextLen)
	}
	ciphertextLen, err := s.rd.u64()
	if err != nil {
		return err
	}
	if ciphertextLen > maxCiphertextBytes || ciphertextLen != plaintextLen {
		return fmt.Errorf("chunk %d: ciphertext length %d invalid (plaintext %d)", chunkIndex, ciphertextLen, plaintextLen)
	}
	if s.delivered+int64(plaintextLen) > s.header.ArchiveByteCount {
		return fmt.Errorf("archive exceeds declared byte count %d", s.header.ArchiveByteCount)
	}
	nonceLen, err := s.rd.u32()
	if err != nil {
		return err
	}
	if int(nonceLen) != s.gcm.NonceSize() {
		return fmt.Errorf("chunk %d: invalid nonce length %d", chunkIndex, nonceLen)
	}
	nonce, err := s.rd.full(int(nonceLen))
	if err != nil {
		return err
	}
	tagLen, err := s.rd.u32()
	if err != nil {
		return err
	}
	if int(tagLen) != s.gcm.Overhead() {
		return fmt.Errorf("chunk %d: invalid tag length %d", chunkIndex, tagLen)
	}

	needed := int(ciphertextLen) + int(tagLen)
	if cap(s.sealedBuf) < needed {
		s.sealedBuf = make([]byte, needed)
	}
	sealed := s.sealedBuf[:needed]
	// File layout writes tag before ciphertext; Go's GCM expects ciphertext||tag.
	if _, err := io.ReadFull(s.rd.r, sealed[int(ciphertextLen):needed]); err != nil {
		return err
	}
	if _, err := io.ReadFull(s.rd.r, sealed[:int(ciphertextLen)]); err != nil {
		return err
	}

	aad := []byte(fmt.Sprintf("SVEX-v2|%d|%d|%d|%d",
		s.header.PartIndex, s.header.TotalParts, chunkIndex, s.header.ArchiveByteCount))

	plaintext, err := s.gcm.Open(sealed[:0], nonce, sealed, aad)
	if err != nil {
		if chunkIndex == 0 {
			return ErrWrongPassword
		}
		return fmt.Errorf("chunk %d: authentication failed (corrupted backup file)", chunkIndex)
	}
	if uint64(len(plaintext)) != plaintextLen {
		return fmt.Errorf("chunk %d: decrypted length %d != declared %d", chunkIndex, len(plaintext), plaintextLen)
	}
	s.delivered += int64(len(plaintext))
	s.expectedChunk++
	s.cur = plaintext
	return nil
}

// decryptVaultToArchive reads a .vault file, derives the key from the password,
// AES-GCM-decrypts every chunk and writes the reconstructed SVAR archive to
// archivePath. Kept for unit tests that exercise the SVAR layer directly.
func decryptVaultToArchive(vaultPath, password, archivePath string) (*vaultHeader, error) {
	in, err := os.Open(vaultPath)
	if err != nil {
		return nil, err
	}
	defer in.Close()

	stream, err := openVaultStream(in, password)
	if err != nil {
		return nil, err
	}

	out, err := os.OpenFile(archivePath, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return nil, err
	}
	bw := bufio.NewWriterSize(out, 1<<20)
	if _, err := io.Copy(bw, stream); err != nil {
		out.Close()
		return nil, err
	}
	if err := bw.Flush(); err != nil {
		out.Close()
		return nil, err
	}
	if err := out.Close(); err != nil {
		return nil, err
	}
	header := stream.header
	return &header, nil
}

// extractVault streams a .vault file directly into outDir (or parses only its
// manifest in listOnly mode) without writing a temporary plaintext archive.
func extractVault(vaultPath, password, outDir string, listOnly bool, naming *namer) (*vaultHeader, []extractedFile, *manifest, error) {
	in, err := os.Open(vaultPath)
	if err != nil {
		return nil, nil, nil, err
	}
	defer in.Close()

	stream, err := openVaultStream(in, password)
	if err != nil {
		return nil, nil, nil, err
	}
	extracted, man, err := extractArchiveReader(stream, outDir, listOnly, naming)
	if err != nil {
		return nil, nil, nil, err
	}
	header := stream.header
	return &header, extracted, man, nil
}

// extractedFile records one media file written to disk.
type extractedFile struct {
	Path      string
	ByteCount int64
	InTrash   bool
}

// extractArchive parses a decrypted SVAR archive file on disk.
func extractArchive(archivePath, outDir string, listOnly bool, naming *namer) ([]extractedFile, *manifest, error) {
	f, err := os.Open(archivePath)
	if err != nil {
		return nil, nil, err
	}
	defer f.Close()
	return extractArchiveReader(f, outDir, listOnly, naming)
}

// extractArchiveReader parses a decrypted SVAR archive stream, reconstructs each
// media blob (decompressing LZFSE chunks as needed) and writes files into outDir.
// When listOnly is true it returns immediately after decoding the manifest without
// decompressing any media payloads.
func extractArchiveReader(src io.Reader, outDir string, listOnly bool, naming *namer) ([]extractedFile, *manifest, error) {
	rd := newReader(src)

	magic, err := rd.full(len(archiveMagic))
	if err != nil {
		return nil, nil, err
	}
	if string(magic) != archiveMagic {
		return nil, nil, fmt.Errorf("internal archive corrupted (bad magic %q)", magic)
	}
	version, err := rd.u8()
	if err != nil {
		return nil, nil, err
	}
	if version != archiveVersion {
		return nil, nil, fmt.Errorf("unsupported archive version %d", version)
	}

	manifestLen, err := rd.u64()
	if err != nil {
		return nil, nil, err
	}
	if manifestLen == 0 || manifestLen > maxManifestBytes {
		return nil, nil, fmt.Errorf("invalid manifest length %d", manifestLen)
	}
	manifestBytes, err := rd.full(int(manifestLen))
	if err != nil {
		return nil, nil, err
	}
	var man manifest
	if err := json.Unmarshal(manifestBytes, &man); err != nil {
		return nil, nil, fmt.Errorf("decode manifest: %w", err)
	}

	blobCount, err := rd.u32()
	if err != nil {
		return nil, nil, err
	}
	if uint64(blobCount) != uint64(len(man.BlobEntries)) {
		return nil, nil, fmt.Errorf("blob count %d does not match manifest entries %d", blobCount, len(man.BlobEntries))
	}

	if listOnly {
		return nil, &man, nil
	}

	// Map each blob path to its richer item record for friendly filenames.
	itemByPath := make(map[string]manifestItem, len(man.Items))
	itemByCompanionPath := make(map[string]manifestItem)
	for _, it := range man.Items {
		itemByPath[it.RelativePath] = it
		if it.LivePhotoCompanionRelativePath != "" {
			itemByCompanionPath[it.LivePhotoCompanionRelativePath] = it
		}
	}
	albumByCoverPath := make(map[string]manifestAlbum)
	for _, album := range man.Albums {
		if album.CoverImageRelativePath != "" {
			albumByCoverPath[album.CoverImageRelativePath] = album
		}
	}
	destByItemPath := make(map[string]string, len(man.Items))

	if naming == nil {
		naming = newNamer(outDir)
	}

	if err := os.MkdirAll(outDir, 0o700); err != nil {
		return nil, nil, err
	}
	root, err := os.OpenRoot(outDir)
	if err != nil {
		return nil, nil, err
	}
	defer root.Close()

	var results []extractedFile
	var payloadBuf []byte
	var decodeBuf []byte

	for i := uint32(0); i < blobCount; i++ {
		pathLen, err := rd.u32()
		if err != nil {
			return nil, nil, err
		}
		if pathLen > maxPathBytes {
			return nil, nil, fmt.Errorf("blob path length %d exceeds limit", pathLen)
		}
		pathBytes, err := rd.full(int(pathLen))
		if err != nil {
			return nil, nil, err
		}
		relativePath := string(pathBytes)

		domain, err := rd.u8()
		if err != nil {
			return nil, nil, err
		}
		expectedBytesU, err := rd.u64()
		if err != nil {
			return nil, nil, err
		}
		if expectedBytesU > math.MaxInt64 {
			return nil, nil, fmt.Errorf("blob %q byte count %d overflows int64", relativePath, expectedBytesU)
		}
		expectedBytes := int64(expectedBytesU)
		manifestEntry := man.BlobEntries[i]
		expectedDomain := manifestEntry.SourceDomain
		if expectedDomain == 0 {
			expectedDomain = domainMedia
		}
		if manifestEntry.RelativePath != relativePath || expectedDomain != domain || manifestEntry.ByteCount != expectedBytes {
			return nil, nil, fmt.Errorf("blob %d header mismatch against manifest (%q)", i, relativePath)
		}
		var dest string
		var inTrash bool
		switch domain {
		case domainMedia:
			dest, inTrash = naming.destination(itemByPath[relativePath])
		case domainLivePhotoCompanion:
			item := itemByCompanionPath[relativePath]
			dest, inTrash = naming.companionDestination(item, destByItemPath[item.RelativePath], relativePath)
		case domainAlbumCover:
			dest = naming.coverDestination(albumByCoverPath[relativePath], relativePath)
		default:
			return nil, nil, fmt.Errorf("unsupported blob domain %d for %q", domain, relativePath)
		}

		out, dest, relDest, err := openUniqueFileInRoot(root, outDir, naming, dest)
		if err != nil {
			return nil, nil, err
		}
		w := bufio.NewWriterSize(out, 1<<20)
		if domain == domainMedia {
			destByItemPath[relativePath] = dest
		}

		if err := readBlobChunks(rd, expectedBytes, w, &payloadBuf, &decodeBuf); err != nil {
			out.Close()
			root.Remove(relDest)
			return nil, nil, fmt.Errorf("%s: %w", relativePath, err)
		}

		if err := w.Flush(); err != nil {
			out.Close()
			root.Remove(relDest)
			return nil, nil, err
		}
		if err := out.Close(); err != nil {
			return nil, nil, err
		}
		results = append(results, extractedFile{Path: dest, ByteCount: expectedBytes, InTrash: inTrash})
	}

	// Drain to EOF so any trailing encrypted chunks are authenticated and ArchiveByteCount is verified.
	trailing, err := io.Copy(io.Discard, rd.r)
	if err != nil {
		return nil, nil, err
	}
	if trailing != 0 {
		return nil, nil, fmt.Errorf("unexpected %d trailing byte(s) after archive end", trailing)
	}

	return results, &man, nil
}

// openUniqueFileInRoot creates a new file inside root without following symlinks
// or overwriting existing files. When a regular file already exists on disk, it
// advances the namer suffix (" (2)", " (3)", ...) until an exclusive create succeeds.
func openUniqueFileInRoot(root *os.Root, outDir string, naming *namer, initialDest string) (*os.File, string, string, error) {
	candidate := initialDest
	for {
		rel, err := filepath.Rel(outDir, candidate)
		if err != nil || rel == "." || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) || filepath.IsAbs(rel) {
			return nil, "", "", fmt.Errorf("refusing to write outside output directory: %q", candidate)
		}

		subDir := filepath.Dir(rel)
		if subDir != "." {
			if info, lerr := root.Lstat(subDir); lerr == nil && info.Mode()&os.ModeSymlink != 0 {
				return nil, "", "", fmt.Errorf("refusing to follow symlink directory %q", subDir)
			}
			if err := root.MkdirAll(subDir, 0o700); err != nil {
				return nil, "", "", err
			}
		}

		if info, lerr := root.Lstat(rel); lerr == nil && info.Mode()&os.ModeSymlink != 0 {
			return nil, "", "", fmt.Errorf("refusing to follow symlink %q", rel)
		}

		f, err := root.OpenFile(rel, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
		if err == nil {
			return f, candidate, rel, nil
		}
		if errors.Is(err, os.ErrExist) {
			candidate = naming.claim(initialDest)
			continue
		}
		return nil, "", "", err
	}
}

// readBlobChunks consumes codec-prefixed chunks until expectedBytes of plaintext
// have been produced, writing the plaintext to w (or discarding it when w is nil
// for list-only mode).
func readBlobChunks(rd *reader, expectedBytes int64, w io.Writer, payloadBuf *[]byte, decodeBuf *[]byte) error {
	var remaining = expectedBytes
	for remaining > 0 {
		codec, err := rd.u8()
		if err != nil {
			return err
		}
		plaintextLen, err := rd.u32()
		if err != nil {
			return err
		}
		if plaintextLen == 0 || plaintextLen > maxPlaintextChunk || int64(plaintextLen) > remaining {
			return fmt.Errorf("invalid chunk plaintext length %d (remaining %d)", plaintextLen, remaining)
		}
		payloadLen, err := rd.u32()
		if err != nil {
			return err
		}
		if payloadLen == 0 || payloadLen > maxPlaintextChunk {
			return fmt.Errorf("invalid chunk payload length %d", payloadLen)
		}
		if cap(*payloadBuf) < int(payloadLen) {
			*payloadBuf = make([]byte, payloadLen)
		}
		payload := (*payloadBuf)[:payloadLen]
		if _, err := io.ReadFull(rd.r, payload); err != nil {
			return err
		}

		var chunk []byte
		switch codec {
		case codecRaw:
			if int(plaintextLen) != len(payload) {
				return fmt.Errorf("raw chunk length mismatch: %d != %d", plaintextLen, len(payload))
			}
			chunk = payload
		case codecLZFSE:
			needed := int(plaintextLen) + 1
			if cap(*decodeBuf) < needed {
				*decodeBuf = make([]byte, needed)
			}
			buf := (*decodeBuf)[:needed]
			n := lzfse.DecodeBufferInto(payload, buf)
			if n != int(plaintextLen) {
				return fmt.Errorf("LZFSE decode produced %d bytes, expected %d", n, plaintextLen)
			}
			chunk = buf[:plaintextLen]
		default:
			return fmt.Errorf("unknown chunk codec %d", codec)
		}

		if w != nil {
			if _, err := w.Write(chunk); err != nil {
				return err
			}
		}
		remaining -= int64(len(chunk))
	}
	if remaining != 0 {
		return fmt.Errorf("blob overran expected size by %d bytes", -remaining)
	}
	return nil
}
