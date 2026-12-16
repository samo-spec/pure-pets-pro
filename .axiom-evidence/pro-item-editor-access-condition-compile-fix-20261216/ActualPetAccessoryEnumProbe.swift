func assignCondition(_ accessory: PetAccessory, isNew: Bool) {
    accessory.condition = isNew ? .new : .used
}
