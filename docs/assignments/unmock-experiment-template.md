# UnMock experiment - &lt;PARTICIPANT_ID&gt;

Unit tests often use mocks (for example,  `@Mock`, `when(...)`, `verify(...)`) to simulate dependencies (i.e. other
classes required by the class under test during the execution of the test). Each mock encodes assumptions about how the
real dependency behaves, but the unit test never checks those assumptions against the real implementations. UnMock is a
framework that uses an LLM to transform existing unit tests into integration tests. It replaces mocked dependencies with
proxies that call the real dependencies while checking the expectations expressed in the original tests.

In this experiment, you will use UnMock on provided unit tests from two open-source Java projects.

For each project, you will:

* Inspect the original unit test
* Generate an integration test using UnMock
* Review the generated code and make corrections where necessary
* Attempt to compile the generated integration test
* Attempt to run the generated integration test

Your main goal is to get the generated code to compile and run successfully in the target project. If it works without
modifications, no changes are needed. Otherwise, please make a reasonable effort to resolve any issues you encounter. If
you cannot resolve a problem after trying, make a note of it and move on.

After working on both projects, you will complete one questionnaire about your experience.

We are evaluating UnMock, not your programming skills. Your experience and feedback, including any issues you encounter,
will help us understand how well the tool works and where it can be improved.

## Experiment Setup

### 1. Check the prerequisites

Make sure you have installed:

- **Java JDK 21**
- **Apache Maven 3.9+**
- **Git**

Check installed versions:

```bash
java -version
mvn -version
git --version
```

### 2. Download and configure UnMock

Clone the UnMock repository:

```bash
git clone https://github.com/FedericoValeri/unmock4j.git
cd unmock4j
```

Create a `.env` file in the root of `unmock4j` with the following contents:

```
MODEL=gpt-6-luna
PROVIDER=openai
OPENAI_API_KEY=secret_key
```

Replace `secret_key` with the following openai api key:

- **OPENAI API KEY**: `<OPENAI_API_KEY>`

_The OpenAI API key provided to you is intended exclusively for testing the Unmock project as part of this research
activity. It is valid for ten days and must not be used for any other purpose, shared with third parties, or used in
other applications. Please keep the key confidential and use it only for the UnMock evaluation._

### 3. Download a target project and its input files

Clone each target project with git into a short directory of your choice (e.g. `C:\repos` or `~/repos`). Do not download
the release zip: on Windows its extraction fails because some paths are too long. `core.longpaths=true` lets Git for
Windows write those paths (it has no effect on Linux/macOS), and `--depth 1` downloads only the tagged release.

```bash
git clone -c core.longpaths=true --depth 1 --branch <PROJECT_1_TAG> <PROJECT_1_GIT_URL>
git clone -c core.longpaths=true --depth 1 --branch <PROJECT_2_TAG> <PROJECT_2_GIT_URL>
```

Input files for each project:

- `<PROJECT_1_NAME>` (tag `<PROJECT_1_TAG>`):
    - SUT.txt: `<PROJECT_1_SUT_URL>`
    - UNIT.txt: `<PROJECT_1_UNIT_URL>`
    - DEPENDENCIES.txt: `<PROJECT_1_DEPENDENCIES_URL>`
- `<PROJECT_2_NAME>` (tag `<PROJECT_2_TAG>`):
    - SUT.txt: `<PROJECT_2_SUT_URL>`
    - UNIT.txt: `<PROJECT_2_UNIT_URL>`
    - DEPENDENCIES.txt: `<PROJECT_2_DEPENDENCIES_URL>`

Also download the related `SUT.txt`, `UNIT.txt`, `DEPENDENCIES.txt` files. These are the inputs UnMock needs to turn a
unit test into an integration test:

- **`UNIT.txt`** contains the Mockito-based JUnit unit test to be transformed. It is the main input: UnMock examines the
  mocked dependencies, their configured behavior, and the interactions being verified.
- **`SUT.txt`** identifies the system under test, i.e the production class exercised by the unit test.
- **`DEPENDENCIES.txt`** contains source code for the mocked dependency types (interfaces or classes). UnMock uses their
  declarations, method signatures, and type information to construct proxies.

## Experiment Procedure

Complete the following steps for each target project.

### 1. Inspect the original unit test

Open the unit test provided in `UNIT.txt` and try to understand it by identifying:

- The class under test (also given in `SUT.txt`).
- The dependencies that are mocked (for example, fields annotated with `@Mock`).
- The behavior configured for the mocks (for example, `when(...).thenReturn(...)`).
- The interactions checked by the test (for example, `verify(...)`).

### 2. Provide the input files to UnMock

Copy the three downloaded files into:

```text
unmock4j/src/main/resources/prompts/human/
```

The directory has to contain the files with exactly these names:

```text
SUT.txt
UNIT.txt
DEPENDENCIES.txt
```

Overwrite existing files with the same names. All these files have to correspond to the project you are currently
evaluating.

### 3. Check the interaction with the LLM

From the root of `unmock4j`, run the following commands to check the connection to the LLM, in order to verify UnMock
configuration has been done properly.

```bash
mvn clean package
java -jar target/unmock-1.0-SNAPSHOT.jar --llm-check
```

If the check fails, please check your internet connection and the `.env` file. If the problem persists, contact
`<CONTACT_EMAIL>`.

### 4. Generate the integration test

From the root of `unmock4j`, run the application:

```bash
java -jar target/unmock-1.0-SNAPSHOT.jar
```

UnMock generates an integration test class and one or more proxy classes (with names ending in `_Proxy`) in its `gen/`
directory.

If you run UnMock again for the same project, first delete that project's folder inside `gen/`. UnMock does not empty
`gen/`, and files left over from the previous
run would be copied and packed with the new ones.

### 5. Compile the integration test

From the root of `unmock4j`, run the appropriate checking script for your operating system. Replace `<local_repo_path>`
with the path of the target project repository in your machine.

- **Windows** (PowerShell):

```bash
.\scripts\check-gen.ps1 -Repo <local_repo_path>
```

- **Linux / macOS** (bash):

```bash
bash scripts/check-gen.sh --repo <local_repo_path>
```

This script will move the UnMock generated files into the target open-source project and compile them. The output of the
script includes:

- **`Module`**: the target project's Maven module.
- **`Target`**: the folder where the generated files were copied.
- **`copy ... -> ...`**: the destination of each copied file.
- The Maven compilation result and any compilation errors.

**Important:** This script checks whether the generated code compiles; it **does not run the integration test**.

**Compilation errors are expected.** If the script ends with `BUILD FAILURE` and lists errors in the generated files
(for example `illegal start of type` on a line containing `REAL_CONFIGURED_INSTANCE`), the script worked correctly: the
generated code often needs manual fixes, and fixing it is the purpose of step 6. You do not need to build the whole
target project or make its own tests pass; only the generated files have to compile.

### 6. Inspect and, if necessary, fix the generated code

Your main goal is to inspect the integration test and proxy classes generated by UnMock and make any necessary changes
to get them to **compile successfully** in the target project.

Follow these steps:

1. Open the cloned target project in an IDE, such as IntelliJ IDEA or Eclipse.
2. Find the generated integration test and proxy classes using the destination paths (`->`) shown by the script. Inspect
   them even if compilation succeeded.
3. **If the code does not compile**, fix the problems you can identify. For example:
    - Incorrect imports, method signatures, or constructor calls.
    - Missing or incorrect dependency initialization.
    - Configuration points marked by `REAL_CONFIGURED_INSTANCE`, where a real dependency instance must be provided.
4. Make **only the changes needed** to get the generated test compiling, and preserve the intentions of the original
   unit test as far as possible.
5. Recompile the code after making changes. From the root of the target project, run the following command, replacing
   `<module>` with the module shown in the checking script's output: `mvn clean test-compile -pl <module> -am`

Note: Do not run `check-gen` again after editing the copied files: it would overwrite your changes.

### 7. Upload the generated and modified files

Before moving to the next project, from the root of `unmock4j` run the packing script for your operating system, with
the same `<local_repo_path>` used in step 5:

- **Windows** (PowerShell):

```bash
.\scripts\pack-gen.ps1 -Repo <local_repo_path>
```

If execution of script is unavailable in your machine, try to run:

```bash
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
```

- **Linux / macOS** (bash):

```bash
bash scripts/pack-gen.sh --repo <local_repo_path>
```

The script creates `unmock-<UnitTest>.zip` in the root of `unmock4j` (the full path is printed at the end). It contains
two folders:

- **`original/`**: the files generated by UnMock, as found in its `gen/` directory.
- **`modified/`**: the same files as they are now in the target project, including your changes from step 6.

Upload the zip file to the following drive:

- **Google Drive folder**: `<DRIVE_FOLDER_LINK>`

## Questionnaire

Complete the questionnaire once, after finishing both projects. It takes approximately 10 minutes.

- Enter your participant code, which you find below. Your name is not collected.
    - **Code**: `<PARTICIPANT_CODE>`
- Rate each statement from 1 (strongly disagree) to 4 (strongly agree), based on the tasks you just completed.
- The open-ended questions are optional but very helpful. In particular, describe what you changed in the generated code
  and why.

**Link to questionnaire**: `<QUESTIONNAIRE_URL>`
