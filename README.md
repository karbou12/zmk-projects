# My zmk-projects to build on my local env.

## My Environment

- Mac : MacBook Air M2
- Native (Not use docker)

## Directory Structure

```
zmk-projects/
  |-tools/
    |-autoenv/
    |-<keyboards>/
      |-build.sh
      |-flash.sh
  |-zmk/
    |-.venv_main/       # for main branch
    |-.venv/            # for 0.3 branch
  |-modules/
  |-config/
  |-zephyr-sdk/
    |-zephyr-sdk-0.16.3/ # for 0.3 branch
    |-zephyr-sdk-0.17.0/ # for main branch
```

## How to build

```
% cd zmk/app
```

by autoenv, user have to select zmk version.

```
% ../../tools/<keyboards>/build.sh
```

```
% ../../tools/<keyboards>/flash.sh
```
