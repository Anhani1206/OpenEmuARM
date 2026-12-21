// Copyright (c) 2026, OpenEmu Team
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//
// THIS SOFTWARE IS PROVIDED BY OpenEmu Team "AS IS" AND ANY
// EXPRESS OR IMPLIED WARRANTIES ARE DISCLAIMED.

import Foundation
import OpenEmuSystem

final class OE3DSSystemController: OESystemController {
    override func serialLookup(for file: OEFile) -> String? {
        let serial = file.readASCIIString(in: NSRange(location: 0, length: 16))
        return serial.isEmpty ? nil : serial
    }
}
