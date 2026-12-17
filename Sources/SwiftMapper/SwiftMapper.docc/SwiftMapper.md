# ``SwiftMapper``

Mappers that read like the type they build, composed from small rules.

## Overview

``Mapper()`` adds an initializer that takes one closure per field. Each
closure is a ``RuleBuilder``, so it can hold a value, a ``Rule``, an array
of rules, an `if`/`switch`, or a `for` loop:

```swift
@Mapper
struct ProfileHeader {
    let avatar: Avatar
    let name: String
    let nickname: String?
}

let header = ProfileHeader(
    avatar: { AvatarRule(input: user.avatarURL) },
    name: { user.displayName },
    nickname: { user.nickname }
)
```

A ``Rule`` is one named mapping step, shaped like a SwiftUI `View`: an
`input`, and a `body` that may return child rules directly.

## Topics

### Mapping into a type

- ``Mapper()``
- ``MapperCanonical()``

### Composing rules

- ``Rule``
- ``RuleBuilder``
