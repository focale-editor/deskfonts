#include "desktop_font_programs.h"

#include <dwrite_2.h>
#include <wrl/client.h>

#include <atomic>
#include <cmath>
#include <cstring>

namespace {
using Microsoft::WRL::ComPtr;
/// Largest font program accepted from one face, matching the Dart limit.
constexpr uint64_t kMaximumFaceBytes = 64 * 1024 * 1024;

/// Largest family inventory accepted from DirectWrite, matching the Dart limit.
constexpr UINT32 kMaximumFamilies = 65536;

/// Supplies one complete grapheme to DirectWrite's installed fallback policy.
class ClusterSource final : public IDWriteTextAnalysisSource {
 public:
  /// Wraps the cluster whose characters need a fallback face.
  explicit ClusterSource(std::wstring text) : text_(std::move(text)) {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** value) override {
    if (!value) return E_POINTER;
    *value = nullptr;
    if (id != __uuidof(IUnknown) && id != __uuidof(IDWriteTextAnalysisSource)) {
      return E_NOINTERFACE;
    }
    *value = static_cast<IDWriteTextAnalysisSource*>(this);
    AddRef();
    return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++references_; }
  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG count = --references_;
    if (count == 0) delete this;
    return count;
  }
  HRESULT STDMETHODCALLTYPE GetTextAtPosition(UINT32 position,
      WCHAR const** text, UINT32* length) override {
    *text = position < text_.size() ? text_.data() + position : nullptr;
    *length = position < text_.size() ? static_cast<UINT32>(text_.size()) - position : 0;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetTextBeforePosition(UINT32 position,
      WCHAR const** text, UINT32* length) override {
    if (position > text_.size()) return E_INVALIDARG;
    *text = position == 0 ? nullptr : text_.data();
    *length = position;
    return S_OK;
  }
  DWRITE_READING_DIRECTION STDMETHODCALLTYPE GetParagraphReadingDirection() override {
    return DWRITE_READING_DIRECTION_LEFT_TO_RIGHT;
  }
  HRESULT STDMETHODCALLTYPE GetLocaleName(UINT32 position, UINT32* length,
      WCHAR const** locale) override {
    if (position > text_.size()) return E_INVALIDARG;
    *length = static_cast<UINT32>(text_.size()) - position;
    *locale = L"en-us";
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetNumberSubstitution(UINT32 position,
      UINT32* length, IDWriteNumberSubstitution** substitution) override {
    if (position > text_.size()) return E_INVALIDARG;
    *length = static_cast<UINT32>(text_.size()) - position;
    *substitution = nullptr;
    return S_OK;
  }
 private:
  /// COM reference count; the creator owns the first reference.
  std::atomic<ULONG> references_{1};

  /// UTF-16 cluster analysed by DirectWrite.
  const std::wstring text_;
};

/// Uses the same stable localized family identity for inventory and lookup.
std::optional<std::wstring> FamilyName(IDWriteFontFamily* family) {
  ComPtr<IDWriteLocalizedStrings> names;
  if (FAILED(family->GetFamilyNames(&names))) return std::nullopt;
  UINT32 index = 0;
  BOOL exists = FALSE;
  if (FAILED(names->FindLocaleName(L"en-us", &index, &exists))) return std::nullopt;
  if (!exists) index = 0;
  UINT32 length = 0;
  if (FAILED(names->GetStringLength(index, &length)) || length == 0 || length > 256) {
    return std::nullopt;
  }
  std::wstring name(length + 1, L'\0');
  if (FAILED(names->GetString(index, name.data(), length + 1))) return std::nullopt;
  name.resize(length);
  return name;
}

/// Reads a bounded fragment from a local font stream, releasing native storage.
std::optional<std::vector<uint8_t>> Read(IDWriteFontFileStream* stream,
    uint64_t size, uint64_t offset, uint64_t length) {
  if (offset > size || length > size - offset || length > kMaximumFaceBytes) {
    return std::nullopt;
  }
  if (length == 0) return std::vector<uint8_t>();
  const void* fragment = nullptr;
  void* context = nullptr;
  if (FAILED(stream->ReadFileFragment(&fragment, offset, length, &context))) {
    return std::nullopt;
  }
  const auto* bytes = static_cast<const uint8_t*>(fragment);
  std::vector<uint8_t> result(bytes, bytes + static_cast<size_t>(length));
  stream->ReleaseFileFragment(context);
  return result;
}

/// Decodes the OpenType container's big-endian directory fields.
uint32_t U32(const std::vector<uint8_t>& bytes, size_t offset) {
  return (uint32_t(bytes[offset]) << 24) | (uint32_t(bytes[offset + 1]) << 16) |
         (uint32_t(bytes[offset + 2]) << 8) | bytes[offset + 3];
}

/// Extracts only the selected collection face, including large TTC containers.
bool ReadTables(IDWriteFontFace* face, DesktopFontFace* result) {
  UINT32 count = 0;
  if (FAILED(face->GetFiles(&count, nullptr)) || count != 1) return false;
  ComPtr<IDWriteFontFile> file;
  if (FAILED(face->GetFiles(&count, file.GetAddressOf()))) return false;
  ComPtr<IDWriteFontFileLoader> loader;
  ComPtr<IDWriteLocalFontFileLoader> local;
  if (FAILED(file->GetLoader(&loader)) || FAILED(loader.As(&local))) return false;
  const void* key = nullptr;
  UINT32 key_size = 0;
  ComPtr<IDWriteFontFileStream> stream;
  if (FAILED(file->GetReferenceKey(&key, &key_size)) ||
      FAILED(loader->CreateStreamFromKey(key, key_size, &stream))) return false;
  UINT64 size = 0;
  if (FAILED(stream->GetFileSize(&size))) return false;
  auto header = Read(stream.Get(), size, 0, 12);
  if (!header) return false;
  uint32_t offset = 0;
  if (U32(*header, 0) == 0x74746366) {
    if (face->GetIndex() >= U32(*header, 8)) return false;
    const auto entry = Read(stream.Get(), size, 12 + uint64_t(face->GetIndex()) * 4, 4);
    if (!entry) return false;
    offset = U32(*entry, 0);
    header = Read(stream.Get(), size, offset, 12);
    if (!header) return false;
  } else if (face->GetIndex() != 0) {
    return false;
  }
  const uint32_t signature = U32(*header, 0);
  if (signature != 0x00010000 && signature != 0x4f54544f && signature != 0x74727565) return false;
  count = (uint32_t((*header)[4]) << 8) | (*header)[5];
  if (count == 0 || count > 256) return false;
  const auto directory = Read(stream.Get(), size, uint64_t(offset) + 12, count * 16);
  if (!directory) return false;
  uint64_t total = 12;  // SFNT offset table.
  for (UINT32 index = 0; index < count; index++) {
    const uint32_t tag = U32(*directory, index * 16);
    const uint32_t start = U32(*directory, index * 16 + 8);
    const uint32_t length = U32(*directory, index * 16 + 12);
    // Exclude the obsolete DSIG signature from the reconstructed program.
    if (tag == 0x44534947) continue;
    total += 16 + ((uint64_t{length} + 3) & ~uint64_t{3});
    if (total > kMaximumFaceBytes || result->tables.count(tag)) return false;
    auto table = Read(stream.Get(), size, start, length);
    if (!table) return false;
    result->tables.emplace(tag, std::move(*table));
  }
  return true;
}
}  // namespace

std::optional<std::vector<std::wstring>> DesktopFontFamilies() {
  ComPtr<IDWriteFactory> factory;
  ComPtr<IDWriteFontCollection> collection;
  if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory),
      reinterpret_cast<IUnknown**>(factory.GetAddressOf()))) ||
      FAILED(factory->GetSystemFontCollection(&collection))) return std::nullopt;
  const UINT32 count = collection->GetFontFamilyCount();
  if (count > kMaximumFamilies) return std::nullopt;
  std::vector<std::wstring> result;
  for (UINT32 index = 0; index < count; index++) {
    ComPtr<IDWriteFontFamily> family;
    if (FAILED(collection->GetFontFamily(index, &family))) return std::nullopt;
    const auto name = FamilyName(family.Get());
    if (name) result.push_back(*name);
  }
  return result;
}

std::optional<DesktopFontFace> ResolveDesktopFont(const std::wstring& family,
    int weight, bool italic, const std::optional<std::wstring>& text) {
  if (family.size() > 256 || weight < 100 || weight > 900 ||
      (text && (text->empty() || text->size() > 128))) return std::nullopt;
  ComPtr<IDWriteFactory2> factory;
  ComPtr<IDWriteFontCollection> collection;
  if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory2),
      reinterpret_cast<IUnknown**>(factory.GetAddressOf()))) ||
      FAILED(factory->GetSystemFontCollection(&collection))) return std::nullopt;
  const auto font_weight = static_cast<DWRITE_FONT_WEIGHT>(weight);
  const auto style = italic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
  ComPtr<IDWriteFont> font;
  if (text) {
    ComPtr<IDWriteFontFallback> fallback;
    if (FAILED(factory->GetSystemFontFallback(&fallback))) return std::nullopt;
    ComPtr<IDWriteTextAnalysisSource> source;
    source.Attach(new ClusterSource(*text));
    UINT32 mapped = 0;
    FLOAT scale = 0;
    if (FAILED(fallback->MapCharacters(source.Get(), 0, static_cast<UINT32>(text->size()),
        collection.Get(), family.empty() ? nullptr : family.c_str(), font_weight,
        style, DWRITE_FONT_STRETCH_NORMAL, &mapped, &font, &scale)) ||
        mapped != text->size() || std::abs(scale - 1.0f) > 0.001f) return std::nullopt;
  } else {
    UINT32 index = 0;
    BOOL exists = FALSE;
    ComPtr<IDWriteFontFamily> selected;
    if (FAILED(collection->FindFamilyName(family.c_str(), &index, &exists)) || !exists ||
        FAILED(collection->GetFontFamily(index, &selected)) ||
        FAILED(selected->GetFirstMatchingFont(font_weight, DWRITE_FONT_STRETCH_NORMAL, style, &font))) return std::nullopt;
  }
  if (!font || font->GetSimulations() != DWRITE_FONT_SIMULATIONS_NONE) return std::nullopt;
  ComPtr<IDWriteFontFamily> selected;
  ComPtr<IDWriteFontFace> face;
  if (FAILED(font->GetFontFamily(&selected)) || FAILED(font->CreateFontFace(&face))) return std::nullopt;
  const auto name = FamilyName(selected.Get());
  if (!name) return std::nullopt;
  DesktopFontFace result{*name, {}};
  if (!ReadTables(face.Get(), &result)) return std::nullopt;
  return result;
}
