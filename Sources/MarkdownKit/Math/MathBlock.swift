//
//  MathBlock.swift
//  MarkdownKit
//
//  Created by Matthias Zenger on 17/10/2026.
//  Copyright © 2026 Matthias Zenger. All rights reserved.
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
/// A formula which is a block of its own: LaTeX between lines with double dollar signs
/// (`$$` … `$$`), a single line `$$ … $$`, or the content of a fenced code block with the info
/// string `math`. The syntax is only recognized by the parsers that support math, such as
/// ``MathMarkdownParser``.
///
/// The generators show the formula as it was written:
/// - ``HtmlGenerator`` creates `<div class="math display">\[…\]</div>` with the LaTeX escaped,
///   which libraries such as KaTeX and MathJax can typeset in a web page. A
///   ``MathHtmlGenerator`` can typeset the formula itself.
/// - The text generators and ``TerminalGenerator`` show the LaTeX between lines with `$$`.
/// - ``AttributedStringGenerator`` shows the LaTeX as a code block. A
///   ``MathAttributedStringGenerator`` shows an image of the typeset formula.
///
public struct MathBlock: CustomBlock {

  /// The LaTeX of the formula, without the dollar signs. It consists of the lines of the
  /// block, separated by line breaks.
  public let tex: String

  /// Creates a block with the given LaTeX.
  public init(tex: String) {
    self.tex = tex
  }

  /// The LaTeX of the formula.
  public var string: String {
    return self.tex
  }

  public func equals(to other: CustomBlock) -> Bool {
    guard let that = other as? MathBlock else {
      return false
    }
    return self.tex == that.tex
  }

  /// The formula is not changed by the inline parser: it does not contain Markdown.
  public func parse(via parser: InlineParser) -> Block {
    return .custom(self)
  }

  /// The formula between lines with `$$`, as it is shown by the text generators. Control
  /// characters of the LaTeX are replaced.
  public var description: String {
    return "$$\n\(self.tex)\n$$"
  }

  public var debugDescription: String {
    return "math(\(self.tex.debugDescription), block)"
  }
}
