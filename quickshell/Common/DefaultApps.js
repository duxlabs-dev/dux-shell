.pragma library

// Values double as callback ids for DesktopService results.
const CATEGORY = {
    WebBrowser: 0,
    FileManager: 1,
    TextEditor: 2,
    ImageViewer: 3,
    VideoPlayer: 4,
    MusicPlayer: 5,
    PDFReader: 6,
    Mail: 7,
    Terminal: 8,
    Calendar: 9,
    Maps: 10,
    WordProcessor: 11,
    Spreadsheet: 12,
    Presentation: 13,
    ArchiveManager: 14
};

// First MIME type of each category is read; all of them are written on pick.
const MIME_TYPES = {
    [CATEGORY.WebBrowser]: ["x-scheme-handler/https", "x-scheme-handler/http", "text/html", "application/xhtml+xml"],
    [CATEGORY.FileManager]: ["inode/directory", "x-scheme-handler/sftp"],
    [CATEGORY.TextEditor]: ["text/plain", "text/markdown", "application/x-zerosize", "text/x-c++src", "text/x-csrc", "text/x-python", "text/x-shellscript", "application/json"],
    [CATEGORY.ImageViewer]: ["image/png", "image/jpeg", "image/gif", "image/bmp", "image/webp", "image/avif", "image/svg+xml", "image/tiff", "image/heic", "image/heif", "image/jxl"],
    [CATEGORY.VideoPlayer]: ["video/mp4", "video/x-matroska", "video/webm", "video/avi", "video/mpeg", "video/quicktime", "video/x-msvideo"],
    [CATEGORY.MusicPlayer]: ["audio/mpeg", "audio/x-flac", "audio/wav", "audio/ogg", "audio/aac", "audio/webm"],
    [CATEGORY.PDFReader]: ["application/pdf", "application/x-ext-pdf", "application/x-bzpdf", "application/x-gzpdf", "application/vnd.comicbook-rar", "application/vnd.comicbook+zip"],
    [CATEGORY.Mail]: ["x-scheme-handler/mailto"],
    [CATEGORY.Calendar]: ["text/calendar", "x-scheme-handler/calendar", "x-scheme-handler/webcal", "x-scheme-handler/webcals"],
    [CATEGORY.Maps]: ["x-scheme-handler/geo"],
    [CATEGORY.WordProcessor]: ["application/vnd.openxmlformats-officedocument.wordprocessingml.document", "application/msword", "application/vnd.oasis.opendocument.text", "application/rtf"],
    [CATEGORY.Spreadsheet]: ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/vnd.ms-excel", "application/vnd.oasis.opendocument.spreadsheet", "text/csv"],
    [CATEGORY.Presentation]: ["application/vnd.openxmlformats-officedocument.presentationml.presentation", "application/vnd.ms-powerpoint", "application/vnd.oasis.opendocument.presentation"],
    [CATEGORY.ArchiveManager]: ["application/zip", "application/x-tar", "application/x-7z-compressed", "application/x-rar", "application/gzip", "application/x-bzip2", "application/x-xz"],
    [CATEGORY.Terminal]: ["terminal"]
};
