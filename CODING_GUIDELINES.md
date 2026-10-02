Coding rules for the twinme-framework:

## 1. General Principles

- Read the top-level `CODING_GUIDELINES.md` and follow the `General Principles`.

## 2. Executors

Executors in `Twinme/Executors` directory should follow the following rules:

- follow the section `4. State machines` in the top-level `CODING_GUIDELINES.md`
- base class should be:
  - `TLAbstractConnectedTwinmeExecutor` if a connection to the signaling service is necessary
     but there is no execution time constraint,
  - `TLAbstractTimeoutTwinmeExecutor` if a connection and an execution time constraint are necessary
  - `TLAbstractTwinmeExecutor`, if there is no connection or timeout constraint.
- the `onTwinlifeOnline()` shall test and clear the state for operations that need
  to be restarted due to network interruption (`TLBaseServiceErrorCodeTwinlifeOffline`)
- the `onOperation()` must be terminated by a call to `stop()` (last step).
- the `onOperation()` is executed exclusively from the twinlife executor's thread.
- inherited `onTwinlifeOffline()`, `stop()`, `onErrorWithOperationId()` must call
  the super method.

## 3. Model classes

- the directory `Twinme/Models` defines the classes, interfaces, enums representing
  the high level models (TLSpace, TLProfile, TLContact, TLGroup, TLInvitation, TLCallReceiver, ...)
- each persisted model class must inherit from `TLTwinmeObject` class.
- each persisted model class must have a companion factory inheriting from `TLTwinmeObjectFactory`.
- the model companion factory must have the same name as the model class with `Factory` appended.
- the model companion factory must implement the required methods of `TLRepositoryObjectFactory`
  protocol, for example TwinmeFramework/Twinme/Models/TLProfile.m
- the model class and companion factory implementation should be defined in the same file whose
  name matches the model class,
- the model classes that inherit from `TLTwinmeObject` must be `@synchronized` for fields
  that can be modified.

## 4. TLTwinmeContext

- the `TLTwinmeContext` interface exposes high level operation used by the UI,
- field members of the `TLTwinmeContext` class must be thread-safe and protected
  by using `@synchronized`.
