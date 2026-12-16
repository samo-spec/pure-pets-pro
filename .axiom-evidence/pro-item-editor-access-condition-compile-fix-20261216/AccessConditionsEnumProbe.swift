func assignCondition(_ accessory: AccessConditionsProbe, isNew: Bool) {
    accessory.condition = isNew ? .new : .used
}
