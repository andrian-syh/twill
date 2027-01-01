# Third-party notices

Twill bundles the code below, so that it needs nothing but Studio. Each part keeps its own license.

## AptInt

| | |
| :--- | :--- |
| Author | fosterchild1 |
| Source | <https://github.com/fosterchild1/AptInt> |
| License | [The Unlicense](https://unlicense.org), which asks for no notice |
| Location | `ReplicatedStorage.Twill.Packages.AptInt` |
| Version | A changed copy. It differs from every commit of the source, and the commit it started from is not recorded |

Only `Twill.BigNumber` reaches it. AptInt does not check what it is given, so `BigNumber` refuses bad input before it gets there.

## Cmdr

| | |
| :--- | :--- |
| Author | Eryn L. K. (evaera) |
| Source | <https://github.com/evaera/Cmdr> |
| License | MIT, below |
| Location | `ServerScriptService.Twill.Packages.Cmdr`. It moves its client half to `ReplicatedStorage.CmdrClient` when it starts |
| Version | Changed in one place: `DefaultEventHandlers` looks for the text channel when an announcement comes. The original waits for it while it loads, and never ends in a game without the default channels |

Only `Twill.Admin` reaches it.

```text
MIT License

Copyright (c) 2018 Eryn L. K.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
