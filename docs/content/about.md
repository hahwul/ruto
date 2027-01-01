+++
title = "About Ruto"
description = "Why Ruto keeps one task name across different development environments."

[extra]
mascot = true
+++

Ruto takes its name from *run* and *route*. It is an open-source task runner written in Crystal and released under the MIT license.

## One task, many ways

A teammate builds locally. Another uses Docker. Both type `ruto build`. Their shared Rutofile describes which tools each implementation needs and which route to try first.

## Predictable failures

Before any shell starts, Ruto checks each candidate and its dependencies. You can inspect the decision with `ruto --dry-run build`. Once a command starts, its exit status decides the result. A compiler error stays visible.

[View the source on GitHub](https://github.com/hahwul/ruto)
