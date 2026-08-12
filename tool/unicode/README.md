# Unicode source data

`UnicodeData-3.0.0.txt` is the official Unicode 3.0.0 data file used to
generate the ECMAScript 5.1 `IdentifierName` and `Zs` range tables. The file is
kept in the repository so regeneration does not depend on the host Ruby's
Unicode database.

- Source: <https://www.unicode.org/Public/3.0-Update/UnicodeData-3.0.0.txt>
- SHA-256: `f41d967bc458ee106f0c3948bfad71cd0860d96c49304e3fd02eaf2bbae4b6d9`
- Data version: Unicode 3.0.0
- License: Unicode License V3. The complete notice is included as
  [`UNICODE-LICENSE.txt`](UNICODE-LICENSE.txt); the authoritative copy is
  <https://www.unicode.org/license.txt>.

Regenerate with:

```sh
ruby script/generate_unicode_tables
```
