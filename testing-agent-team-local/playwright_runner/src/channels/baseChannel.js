class BaseChannel {
  constructor(name) {
    this.name = name;
    this.selectors = {};
  }

  async typeMessage(_page, _message) {
    throw new Error(`typeMessage not implemented for ${this.name}`);
  }

  async waitForResponse(_page, _timeout) {
    throw new Error(`waitForResponse not implemented for ${this.name}`);
  }
}

module.exports = { BaseChannel };
