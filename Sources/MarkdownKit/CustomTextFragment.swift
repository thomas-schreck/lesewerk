//
//  CustomTextFragment.swift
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
/// Protocol `CustomTextFragment` defines the interface for custom Markdown text fragments
/// that are implemented externally (i.e. not by the MarkdownKit framework).
///
public protocol CustomTextFragment: CustomStringConvertible,
                                    CustomDebugStringConvertible,
                                    Sendable {
  
  /// Returns true if this fragment and `other` are equal. A custom fragment compares itself with
  /// another one by checking that `other` is of its own type and comparing their contents.
  func equals(to other: CustomTextFragment) -> Bool
  
  /// Returns the fragment that replaces this one when `transformer` processes a text. A fragment
  /// which contains text calls `transformer.transform(_:)` for it, so that inline markup within
  /// it is recognized.
  func transform(via transformer: InlineTransformer) -> TextFragment
  
  /// The text of the fragment without any markup.
  var rawDescription: String { get }
  
}

