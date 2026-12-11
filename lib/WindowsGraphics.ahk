#Requires AutoHotkey v2.0

; Windows Graphics Device Interface and GDI+ calls used by the overlays and tests.
; https://learn.microsoft.com/en-us/windows/win32/gdiplus/-gdiplus-flatapi-flat

Gdip_Startup() {
    static token := 0
    if token
        return token

    ; Keep the system library loaded for the lifetime of the drawing handles.
    module := DllCall('kernel32\LoadLibraryExW', 'WStr', 'gdiplus.dll', 'Ptr', 0, 'UInt', 0x800, 'Ptr')
    if !module
        throw OSError()
    input := Buffer(A_PtrSize * 2 + 8, 0)
    NumPut('UInt', 1, input)
    status := DllCall('gdiplus\GdiplusStartup', 'UPtr*', &token, 'Ptr', input, 'Ptr', 0)
    if status {
        DllCall('kernel32\FreeLibrary', 'Ptr', module)
        throw Error('Could not initialize Windows GDI+. Status ' status)
    }
    return token
}

CreateDIBSection(width, height) {
    ; A 32-bit device-independent bitmap for per-pixel alpha, stored bottom-up.
    info := Buffer(40, 0)
    NumPut('UInt', info.Size, 'Int', width, 'Int', height, 'UShort', 1, 'UShort', 32, info)
    return DllCall('gdi32\CreateDIBSection', 'Ptr', 0, 'Ptr', info, 'UInt', 0,
        'Ptr*', &pixels := 0, 'Ptr', 0, 'UInt', 0, 'Ptr')
}

CreateCompatibleDC(dc := 0) => DllCall('gdi32\CreateCompatibleDC', 'Ptr', dc, 'Ptr')
SelectObject(dc, object) => DllCall('gdi32\SelectObject', 'Ptr', dc, 'Ptr', object, 'Ptr')
DeleteDC(dc) => DllCall('gdi32\DeleteDC', 'Ptr', dc)
DeleteObject(object) => DllCall('gdi32\DeleteObject', 'Ptr', object)
GetDC(hwnd := 0) => DllCall('user32\GetDC', 'Ptr', hwnd, 'Ptr')
ReleaseDC(dc, hwnd := 0) => DllCall('user32\ReleaseDC', 'Ptr', hwnd, 'Ptr', dc)

UpdateLayeredWindow(hwnd, dc, x, y, width, height) {
    position := Buffer(8)
    size := Buffer(8)
    source := Buffer(8, 0)
    blend := Buffer(4, 0)
    NumPut('Int', x, 'Int', y, position)
    NumPut('Int', width, 'Int', height, size)
    NumPut('UChar', 255, 'UChar', 1, blend, 2) ; Full opacity with source alpha.
    return DllCall('user32\UpdateLayeredWindow', 'Ptr', hwnd, 'Ptr', 0, 'Ptr', position,
        'Ptr', size, 'Ptr', dc, 'Ptr', source, 'UInt', 0, 'Ptr', blend, 'UInt', 2)
}

Gdip_GraphicsFromHDC(dc) {
    DllCall('gdiplus\GdipCreateFromHDC', 'Ptr', dc, 'Ptr*', &graphics := 0)
    return graphics
}

Gdip_GraphicsClear(graphics, argb := 0) => DllCall('gdiplus\GdipGraphicsClear', 'Ptr', graphics, 'UInt', argb)
Gdip_DeleteGraphics(graphics) => DllCall('gdiplus\GdipDeleteGraphics', 'Ptr', graphics)

Gdip_BrushCreateSolid(argb) {
    DllCall('gdiplus\GdipCreateSolidFill', 'UInt', argb, 'Ptr*', &brush := 0)
    return brush
}

Gdip_FillRectangle(graphics, brush, x, y, width, height) {
    return DllCall('gdiplus\GdipFillRectangle', 'Ptr', graphics, 'Ptr', brush,
        'Float', x, 'Float', y, 'Float', width, 'Float', height)
}

Gdip_DeleteBrush(brush) => DllCall('gdiplus\GdipDeleteBrush', 'Ptr', brush)

Gdip_FontFamilyCreate(name) {
    DllCall('gdiplus\GdipCreateFontFamilyFromName', 'WStr', name, 'Ptr', 0, 'Ptr*', &family := 0)
    return family
}

Gdip_FontCreate(family, size, style) {
    ; Size is in the same world units as the overlay layout.
    DllCall('gdiplus\GdipCreateFont', 'Ptr', family, 'Float', size, 'Int', style, 'Int', 0, 'Ptr*', &font := 0)
    return font
}

Gdip_DeleteFont(font) => DllCall('gdiplus\GdipDeleteFont', 'Ptr', font)

Gdip_StringFormatCreate(flags) {
    DllCall('gdiplus\GdipCreateStringFormat', 'Int', flags, 'UShort', 0, 'Ptr*', &format := 0)
    return format
}

Gdip_SetStringFormatAlign(format, align) => DllCall('gdiplus\GdipSetStringFormatAlign', 'Ptr', format, 'Int', align)
Gdip_DeleteStringFormat(format) => DllCall('gdiplus\GdipDeleteStringFormat', 'Ptr', format)
Gdip_SetTextRenderingHint(graphics, hint) => DllCall('gdiplus\GdipSetTextRenderingHint', 'Ptr', graphics, 'Int', hint)

CreateRectF(&rect, x, y, width, height) {
    rect := Buffer(16)
    NumPut('Float', x, 'Float', y, 'Float', width, 'Float', height, rect)
}

Gdip_DrawString(graphics, text, font, format, brush, &rect) {
    return DllCall('gdiplus\GdipDrawString', 'Ptr', graphics, 'WStr', text, 'Int', -1, 'Ptr', font,
        'Ptr', rect, 'Ptr', format, 'Ptr', brush)
}

Gdip_MeasureString(graphics, text, font, format, &rect) {
    bounds := Buffer(16, 0)
    DllCall('gdiplus\GdipMeasureString', 'Ptr', graphics, 'WStr', text, 'Int', -1, 'Ptr', font,
        'Ptr', rect, 'Ptr', format, 'Ptr', bounds, 'Int*', &characters := 0, 'Int*', &lines := 0)
    return Format('{}|{}|{}|{}|{}|{}', NumGet(bounds, 0, 'Float'), NumGet(bounds, 4, 'Float'),
        NumGet(bounds, 8, 'Float'), NumGet(bounds, 12, 'Float'), characters, lines)
}

Gdip_CreateBitmapFromHBITMAP(bitmap) {
    DllCall('gdiplus\GdipCreateBitmapFromHBITMAP', 'Ptr', bitmap, 'Ptr', 0, 'Ptr*', &image := 0)
    return image
}

Gdip_SaveBitmapToFile(image, path) {
    ; The test captures use the built-in Windows PNG encoder.
    if !RegExMatch(path, 'i)\.png$')
        throw ValueError('Expected a PNG capture path.', , path)
    encoder := Buffer(16)
    DllCall('ole32\CLSIDFromString', 'WStr', '{557CF406-1A04-11D3-9A73-0000F81EF32E}', 'Ptr', encoder)
    return DllCall('gdiplus\GdipSaveImageToFile', 'Ptr', image, 'WStr', path, 'Ptr', encoder, 'Ptr', 0)
}

Gdip_DisposeImage(image) => DllCall('gdiplus\GdipDisposeImage', 'Ptr', image)
