/// The container of the previewed file: it picks the demuxer options.
///
/// It is not sniffed from the content, because the file is incomplete: whoever
/// opens the preview already knows it from the name, and a wrong option for
/// an MP4 costs a read to the end of the file (see `mpvOptionsFor`).
enum PreviewFormat { matroska, mp4, mp3, avi, other }
