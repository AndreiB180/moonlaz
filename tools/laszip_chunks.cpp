// Compresses points with LASzip, with options that its Python package does not offer:
// chunks of variable size and all versions of the compression scheme.
//
//     laszip_chunks <point format> <record size> <version> <offset> [<points> ...]
//
// The numbers at the end are the sizes of the chunks; without them the chunk size is
// 50000. Reads the points from the standard input. Writes the length of the laszip
// record as four bytes, the record, and the compressed points as they appear in a file
// from the given offset on.
//
// Build it in the folder src of LASzip:
//
//     c++ -std=c++17 -O2 -I. -I../include/laszip -o laszip_chunks
//       <this file> laszip.cpp laswrite*.cpp arithmetic*.cpp
//       integercompressor.cpp lasmessage.cpp mydefs.cpp

#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <iterator>
#include <sstream>
#include <string>
#include <vector>

#include "bytestreamin_array.hpp"
#include "bytestreamout_ostream.hpp"
#include "lasreaditemraw.hpp"
#include "laswritepoint.hpp"

static void check(bool ok, const char *what) {
  if (!ok) {
    std::fprintf(stderr, "%s failed\n", what);
    std::exit(1);
  }
}

int main(int argc, char **argv) {
  check(argc >= 5, "reading the arguments");
  const int format = std::atoi(argv[1]);
  const size_t size = std::atoi(argv[2]);
  const int version = std::atoi(argv[3]);
  const size_t offset = std::atoi(argv[4]);
  std::string points((std::istreambuf_iterator<char>(std::cin)), {});

  LASzip laszip;
  check(laszip.setup(format, size, format < 6 ? LASZIP_COMPRESSOR_POINTWISE_CHUNKED
                                              : LASZIP_COMPRESSOR_LAYERED_CHUNKED), "setup");
  check(laszip.request_version(version), "request_version");
  const bool variable = argc > 5;
  if (variable) check(laszip.set_chunk_size(0xffffffff), "set_chunk_size");

  std::stringstream out(std::string(offset, '\0'),
                        std::ios::in | std::ios::out | std::ios::binary | std::ios::ate);
  ByteStreamOutOstreamLE stream(out);
  LASwritePoint writer;
  check(writer.setup(laszip.num_items, laszip.items, &laszip), "setup of the writer");
  check(writer.init(&stream), "init");
  // LASzip has the points of formats 6 to 10 in another form in memory; its own reader
  // makes them
  ByteStreamInArrayLE bytes(reinterpret_cast<const U8 *>(points.data()), points.size());
  LASreadItemRaw_POINT14_LE reader;
  reader.init(&bytes);
  size_t at = 0;
  auto write = [&](size_t count) {
    for (; count > 0; count--) {
      std::vector<const unsigned char *> items;
      alignas(8) unsigned char point14[64] = {};
      if (format >= 6) {
        U32 context = 0;
        bytes.seek(at);
        reader.read(point14, context);
        reinterpret_cast<LAStempReadPoint10 *>(point14)->extended_point_type = 1;
      }
      for (int i = 0; i < laszip.num_items; i++) {
        items.push_back(reinterpret_cast<const unsigned char *>(points.data()) + at);
        if (laszip.items[i].type == LASitem::POINT14) items.back() = point14;
        at += laszip.items[i].size;
      }
      check(writer.write(items.data()), "write");
    }
  };
  if (variable) {
    for (int i = 5; i < argc; i++) {
      if (i > 5) check(writer.chunk(), "chunk");
      write(std::atoi(argv[i]));
    }
  } else {
    write(points.size() / size);
  }
  check(at == points.size(), "using all points");
  check(writer.done(), "done");

  unsigned char *record;
  int length;
  check(laszip.pack(record, length), "pack");
  const unsigned char head[4] = {(unsigned char)length, (unsigned char)(length >> 8), 0, 0};
  std::fwrite(head, 1, 4, stdout);
  std::fwrite(record, 1, length, stdout);
  const std::string file = out.str();
  std::fwrite(file.data() + offset, 1, file.size() - offset, stdout);
}
