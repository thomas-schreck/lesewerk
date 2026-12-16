//
//  CustomBlock.swift
//  MarkdownKit
//
//  Created by Matthias Zenger on 12/05/2021.
//  Copyright © 2021 Google LLC.
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import Foundation

///
/// Protocol `CustomBlock` defines the interface of custom Markdown elements that are implemented
/// externally (i.e. not by the MarkdownKit framework).
///
public protocol CustomBlock: CustomStringConvertible, CustomDebugStringConvertible, Sendable {
  
  /// The raw text of the block, without any markup. A default implementation returns the empty
  /// string.
  var string: String { get }
  
  /// Returns true if this block and `other` are equal. A custom block compares itself with another
  /// one by checking that `other` is of its own type and comparing their contents.
  func equals(to other: CustomBlock) -> Bool
  
  /// Returns the block that replaces this one after the inline markup in its content has been
  /// parsed by `parser`. A block which contains text calls `parser.transform(_:)` for it.
  func parse(via parser: InlineParser) -> Block
  
}

extension CustomBlock {
  /// By default, the custom block does not have any raw string content.
  public var string: String {
    return ""
  }
}
