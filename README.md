# Word Template Variable Replacer

A command-line tool that replaces `${var_name}` placeholders in a Word
`.docx` document and writes the result to a separate file.

## Usage

```shell
dart run word_template_var_replacer <input.docx> <output.docx> --var name=value
```

Specify each variable with `--var` (or `-D`), once per variable:

```shell
dart run word_template_var_replacer template.docx result.docx --var customer=Acme --var contact="Jane Doe"
```

Variable names must start with a letter or underscore and may contain letters,
digits, and underscores. A placeholder without a matching variable is left
unchanged. Placeholders can span multiple formatted text runs in a paragraph.
Variables in the document body, headers, footers, and other Word XML parts are
replaced. Use `--verbose` to print the number of replacements.

## Build and use on Windows

Install the Dart SDK on the build machine, open PowerShell in the project
directory, and compile the standalone executable:

```powershell
.\tool\build_windows.ps1
```

The script resolves the Dart dependencies and creates
`build\word_template_var_replacer.exe`. The Dart SDK is needed to build the
executable, but not to run it.

Run the executable directly:

```powershell
.\build\word_template_var_replacer.exe template.docx result.docx --var customer=Acme --var "contact=Jane Doe"
```

To invoke `word_template_var_replacer` from any Command Prompt or PowerShell
window, add the project's absolute `build` folder path to your Windows user
`Path` environment variable, then open a new terminal. After that, use:

```powershell
word_template_var_replacer template.docx result.docx --var customer=Acme
```
