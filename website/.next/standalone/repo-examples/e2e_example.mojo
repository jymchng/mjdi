# mjdi end-to-end example (PRD section 4 developer experience)
from mjdi import Container, Injectable, Inject, Registry

struct UserRepository(Injectable):
    def find_by_id(self, user_id: Int) -> String:
        return String("User-") + String(user_id)

struct Logger(Injectable):
    def info(self, message: String) -> String:
        return String("[info] ") + message

struct UserService(Injectable):
    var repository: Inject[UserRepository]
    var logger: Inject[Logger]

    def get_user(self, user_id: Int) -> String:
        return self.logger.value().info(self.repository.value().find_by_id(user_id))

def main() raises:
    comptime app_registry = (
        Registry()
        .register[UserRepository]()
        .register[Logger]()
        .register[UserService]()
    )
    var app = Container[type_of(app_registry)]()
    var service = app.resolve[UserService]()
    print(service.get_user(42))
